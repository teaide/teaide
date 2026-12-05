open QCheck2

let session = Protocol.Session_id "s"
let goal = Protocol.Goal_id "g1"

(** How the model says one agent of the goal last ended. *)
type ending = Working | Finished | Budget | Other

(** The model of one goal's history, built action by action beside its events. *)
type model = {
  phase : [ `Absent | `Written | `Launched | `Over_budget | `Ended ];
  budget : int;
  spent : int;
  agents : (string * (string option * string * ending)) list;  (** Each agent, oldest first: its parent, task and ending. *)
  parts : string list;  (** What the planner's summary lists, once it finished. *)
  events : Protocol.body list;  (** Newest first. *)
}

let empty = { phase = `Absent; budget = 0; spent = 0; agents = []; parts = []; events = [] }
let told model body = { model with events = body :: model.events }
let open_agents model = List.filter (fun (_, (_, _, ending)) -> ending = Working) model.agents

let ended model agent ending =
  { model with agents = List.map (fun (id, (parent, task, before)) -> (id, (parent, task, if id = agent then ending else before))) model.agents }

let step model (action, number) =
  let agent_named = Printf.sprintf "a%d" (List.length model.agents + 1) in
  let planner = List.find_opt (fun (_, (parent, _, _)) -> parent = None) model.agents in
  let picked = List.nth_opt (open_agents model) (number mod max 1 (List.length (open_agents model))) in
  match (action, model.phase) with
  | 0, `Absent -> told { model with phase = `Written } (Goal_created { goal; text = "the goal" })
  | 1, `Written -> told { model with phase = `Launched; budget = 100 + number } (Goal_launched { goal; budget = 100 + number; branch = "teaide/g1"; model = "replay" })
  | 2, `Launched when planner = None ->
      told { model with agents = model.agents @ [ (agent_named, (None, "Plan the goal", Working)) ] }
        (Agent_spawned { agent = Agent_id agent_named; goal; parent = None; task = "Plan the goal"; title = None; role = None })
  | 3, `Launched -> (
      match picked with
      | Some (agent, _) -> told { model with spent = model.spent + number } (Budget_tick { agent = Agent_id agent; input_tokens = number; output_tokens = 0; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None })
      | None -> model)
  | 4, `Launched -> (
      match planner with
      | Some (agent, (_, _, Working)) ->
          let parts = List.init (1 + (number mod 4)) (fun index -> Printf.sprintf "part %d" (index + 1)) in
          told { (ended model agent Finished) with parts }
            (Agent_finished { agent = Agent_id agent; summary = "The plan:\n" ^ String.concat "\n" (List.map (fun part -> "- " ^ part) parts) })
      | Some _ | None -> model)
  | 5, `Launched -> (
      let begun = List.filter_map (fun (_, (parent, task, _)) -> Option.map (fun _ -> task) parent) model.agents in
      match (planner, List.find_opt (fun part -> not (List.mem part begun)) model.parts) with
      | Some (parent, (_, _, Finished)), Some task ->
          told { model with agents = model.agents @ [ (agent_named, (Some parent, task, Working)) ] }
            (Agent_spawned { agent = Agent_id agent_named; goal; parent = Some (Agent_id parent); task; title = None; role = None })
      | _ -> model)
  | 6, `Launched -> (
      match picked with
      | Some (agent, _) -> told (ended model agent Budget) (Agent_stopped { agent = Agent_id agent; cause = Budget_spent })
      | None -> model)
  | 7, `Launched -> (
      match picked with
      | Some (agent, (Some _, _, _)) when number mod 2 = 0 -> told (ended model agent Finished) (Agent_finished { agent = Agent_id agent; summary = "done" })
      | Some (agent, _) -> told (ended model agent Other) (Agent_faulted { agent = Agent_id agent; fault = Reply_missing })
      | None -> model)
  | 8, `Launched when open_agents model = [] ->
      told { model with phase = `Over_budget } (Goal_ended { goal; ending = Over_budget { spent = model.spent; budget = model.budget; over = None } })
  | 9, `Launched when open_agents model = [] -> told { model with phase = `Ended } (Goal_ended { goal; ending = Completed { merged = 0 } })
  | 10, `Over_budget ->
      let budget = model.spent + 1 + number in
      let raised = told { model with phase = `Launched; budget } (Goal_budget_raised { goal; previous = model.budget; budget; by = "tester" }) in
      List.fold_left
        (fun model (agent, (_, _, ending)) ->
          match ending with
          | Budget -> told (ended model agent Working) (Agent_resumed { agent = Agent_id agent; replayed = 0 })
          | Working | Finished | Other -> model)
        raised raised.agents
  | _ -> model

let histories = Gen.(map (List.fold_left step empty) (list_size (int_range 0 60) (pair (int_range 0 10) (int_range 0 500))))
let events model = List.mapi (fun index body -> { Protocol.seq = index + 1; ts = 0.; session; body }) (List.rev model.events)
let print model = String.concat "\n" (List.map (fun event -> Yojson.Safe.to_string (Protocol.event_to_json event)) (events model))

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"the course of a goal is what its history says, with the tokens its agents spent" ~count ~print histories (fun model ->
          match (Agents.Course.of_events goal (events model), model.phase) with
          | Unknown, `Absent | Starting, `Written | Ended _, `Ended -> true
          | Running { budget; spent }, `Launched -> (budget = model.budget && spent = model.spent) || Test.fail_reportf "running at %d of %d" spent budget
          | Spent spent, `Over_budget -> (spent.budget = model.budget && spent.spent = model.spent) || Test.fail_report "spent with other numbers"
          | _ -> Test.fail_report "another course");
      Test.make ~name:"only a goal its budget stopped is raised, never to its spending or below, and it runs again" ~count
        ~print:Print.(pair print int)
        Gen.(pair histories (int_range 0 2000))
        (fun (model, asked) ->
          let course = Agents.Course.of_events goal (events model) in
          match (Agents.Course.raised course ~budget:asked, model.phase) with
          | Ok raised, `Over_budget when asked > model.spent -> (
              let after = step model (10, asked - model.spent - 1) in
              match Agents.Course.of_events goal (events after) with
              | Running { budget; spent } ->
                  (budget = asked && spent = model.spent && raised.budget = asked
                  && Result.is_error (Agents.Course.raised (Running { budget; spent }) ~budget:(asked + 1)))
                  || Test.fail_report "raised to other numbers, or raised again while running"
              | _ -> Test.fail_report "not running after the raise")
          | Error (Below_spent { spent; asked = refused }), `Over_budget when asked <= model.spent -> spent = model.spent && refused = asked
          | Error Not_found, `Absent | Error Still_running, (`Written | `Launched) | Error Not_spent, `Ended -> true
          | Ok _, _ -> Test.fail_report "raised a goal that may not be raised"
          | Error _, _ -> Test.fail_report "refused for another reason");
      Test.make ~name:"a goal goes on with exactly the agents its budget stopped, and plans again when its planner stopped" ~count ~print histories
        (fun model ->
          match Agents.Course.of_events goal (events model) with
          | Spent { plan = Planned { planner = Agent_id planner; parts }; _ } ->
              let children = List.filter (fun (_, (parent, _, _)) -> parent = Some planner) model.agents in
              List.length parts = List.length model.parts
              && List.for_all2
                   (fun (part : Agents.Course.part) task ->
                     match (part, List.find_opt (fun (_, (_, child_task, _)) -> child_task = task) children) with
                     | Unstarted unstarted, None -> unstarted.brief = task
                     | Resumable stopped, Some (agent, (_, _, Budget)) -> stopped.agent = Agent_id agent && stopped.task = task
                     | Settled (Agent_id settled), Some (agent, (_, _, (Finished | Other))) -> settled = agent
                     | _ -> false)
                   parts model.parts
              || Test.fail_report "a part does not match its agent"
          | Spent { plan = Unplanned stopped; _ } -> (
              match (stopped, List.find_opt (fun (_, (parent, _, _)) -> parent = None) model.agents) with
              | None, None -> true
              | Some stopped, Some (agent, (_, _, ending)) -> stopped.agent = Agent_id agent && ending <> Finished
              | _ -> Test.fail_report "the planner to resume is not the goal's")
          | Unknown | Starting | Running _ | Ended _ -> true);
    ]
