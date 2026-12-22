open QCheck2

(** One goal's story: its words, whether agents ran it, its workers' titles, what they asked and whether the goal ended. *)
type story = { words : string; launched : [ `Launched | `Written ]; workers : string list; asks : (int * [ `Question | `Consent ] * [ `Answered | `Open ]) list; ending : [ `Ended | `Running ] }

let word = Gen.oneof_list [ "Fix"; "the"; "posts"; "API"; "crash"; "unique"; "names"; "в"; "прелюдии"; "widget"; "2048" ]
let words = Gen.map (String.concat " ") (Gen.list_size (Gen.int_range 1 5) word)

let story =
  let open Gen in
  map5
    (fun words launched workers asks ending -> { words; launched; workers; asks; ending })
    words
    (oneof_list [ `Launched; `Written ])
    (list_size (int_range 0 3) words)
    (list_size (int_range 0 4) (triple (int_range 0 3) (oneof_list [ `Question; `Consent ]) (oneof_list [ `Answered; `Open ])))
    (oneof_list [ `Ended; `Running ])

let goal_key index = "g" ^ string_of_int (index + 1)
let planner index = goal_key index ^ "p"
let worker index at = goal_key index ^ "w" ^ string_of_int at

let told index story =
  let goal = Protocol.Goal_id (goal_key index) in
  let agents = planner index :: List.mapi (fun at _ -> worker index at) story.workers in
  let asked =
    List.concat
      (List.mapi
         (fun at (whom, kind, answer) ->
           let agent = Protocol.Agent_id (List.nth agents (whom mod List.length agents)) and key = goal_key index ^ "k" ^ string_of_int at in
           let opened, closed =
             match kind with
             | `Question -> (Protocol.Decision_asked { decision = Decision_id key; agent; question = "Which one?"; options = [ "A"; "B" ]; elsewhere = None; command = None }, Protocol.Decision_answered { decision = Decision_id key; choice = "A"; by = None })
             | `Consent ->
                 ( Protocol.Consent_asked { consent = Consent_id key; asker = For_agent agent; call = Teagent_question { question = "Send it?" }; steered = None; reach = None; said = None; control = None; binds = None; question = None },
                   Protocol.Consent_answered { consent = Consent_id key; grant = Once; by = None } )
           in
           match answer with `Answered -> [ opened; closed ] | `Open -> [ opened ])
         story.asks)
  in
  [ Protocol.Goal_created { goal; text = story.words } ]
  @ (match story.launched with `Launched -> [ Protocol.Goal_launched { goal; budget = 400000; branch = "teaide/" ^ goal_key index; model = "replay" } ] | `Written -> [])
  @ [ Protocol.Agent_spawned { agent = Agent_id (planner index); goal; parent = None; task = "Plan the goal"; title = Some "Plan the goal"; role = None } ]
  @ List.mapi (fun at title -> Protocol.Agent_spawned { agent = Agent_id (worker index at); goal; parent = Some (Agent_id (planner index)); task = title; title = Some title; role = None }) story.workers
  @ asked
  @ match story.ending with `Ended -> [ Protocol.Goal_ended { goal; ending = Stopped } ] | `Running -> []

let interleaved stories =
  let open Gen in
  let lists = List.mapi told stories in
  let rec go lists =
    match List.filter (fun list -> list <> []) lists with
    | [] -> pure []
    | live -> int_bound (List.length live - 1) >>= fun pick -> let chosen = List.nth live pick in map (fun rest -> List.hd chosen :: rest) (go (List.mapi (fun at list -> if at = pick then List.tl list else list) live))
  in
  go lists

let scenario = Gen.(list_size (int_range 1 3) story >>= fun stories -> map (fun bodies -> (stories, bodies)) (interleaved stories))

let events bodies = List.mapi (fun at body -> { Protocol.seq = at + 1; ts = float_of_int at; session = Session_id "s"; body }) bodies
let source name bodies = Yojson.Safe.Util.to_list (List.assoc name (Widgets.Rows.sources ~standing:(fun _ -> Widgets.Standing.Here) (events bodies)))
let field name json = Yojson.Safe.Util.(to_string (member name json))
let print (stories, _) = String.concat " | " (List.map (fun story -> Printf.sprintf "%S %d workers %d asks" story.words (List.length story.workers) (List.length story.asks)) stories)

(** What the watchdog and the agent journal about one running agent, in order. *)
type said = Quiet of Protocol.agent_wait | Back | Retried | Ticked | Stepped | Asked | Answered

let said = Gen.oneof_list [ Quiet Awaiting_model; Quiet (Awaiting_tool { tool = "shell" }); Quiet Own_work; Back; Retried; Ticked; Stepped; Asked; Answered ]
let watched = Gen.pair (Gen.list_size (Gen.int_range 0 12) said) (Gen.oneof_list [ `Finished; `Working ])

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"an agent reads not responding, with why, exactly while its last word from the watchdog is that it went quiet and nothing it did since"
        ~count
        ~print:(fun (steps, _) -> string_of_int (List.length steps) ^ " steps")
        watched
        (fun (steps, ending) ->
          let agent = Protocol.Agent_id "a2" in
          let bodies =
            [ Protocol.Goal_created { goal = Goal_id "g1"; text = "Fix it" }; Agent_spawned { agent; goal = Goal_id "g1"; parent = None; task = "Plan the goal"; title = Some "Plan the goal"; role = None } ]
            @ List.mapi
                (fun at step ->
                  match step with
                  | Quiet waiting -> Protocol.Agent_unresponsive { agent; minutes = 5; waiting }
                  | Back -> Agent_responding { agent }
                  | Retried -> Agent_retried { agent; replayed = at }
                  | Ticked -> Budget_tick { agent; input_tokens = 1; output_tokens = 1; counted = None; cached_tokens = None; written_tokens = None; model = None; step = None; over = None }
                  | Stepped -> Agent_step { agent; step = at; description = "Reading" }
                  | Asked -> Decision_asked { decision = Decision_id ("q" ^ string_of_int at); agent; question = "Which?"; options = [ "A" ]; elsewhere = None; command = None }
                  | Answered -> Decision_answered { decision = Decision_id ("q" ^ string_of_int (at - 1)); choice = "A"; by = None })
                steps
            @ match ending with `Finished -> [ Agent_finished { agent; summary = "Done" } ] | `Working -> []
          in
          let row = List.hd (source "agents" bodies) in
          let rec last_word = function
            | [] -> `Heard
            | Quiet waiting :: _ -> `Quiet waiting
            | (Back | Retried | Ticked | Stepped) :: _ -> `Heard
            | (Asked | Answered) :: rest -> last_word rest
          in
          let waits = List.length (source "decisions" bodies) > 0 in
          let quiet = field "quiet" row and state = field "state" row in
          match (ending = `Finished, waits, last_word (List.rev steps)) with
          | _, true, _ -> state = "needs-you" || Test.fail_reportf "a question waits, yet %s" state
          | true, false, _ -> (state = "done" && quiet = "") || Test.fail_reportf "finished, yet %s %S" state quiet
          | false, false, `Quiet waiting ->
              (state = "unresponsive"
              && quiet = match waiting with Awaiting_model -> "It asked the model and no reply came." | Awaiting_tool { tool } -> "It called " ^ tool ^ " and no answer came." | Own_work -> "No model call or tool of it is open, and it did nothing.")
              || Test.fail_reportf "quiet, yet %s %S" state quiet
          | false, false, `Heard -> (state <> "unresponsive" && quiet = "") || Test.fail_reportf "heard, yet %s %S" state quiet);
      Test.make ~name:"a goal's branch is labelled by its words, each worker's branch by the goal and the worker, nothing more and never by a bare id" ~count ~print scenario
        (fun (stories, bodies) ->
          let listed = List.map (fun row -> (field "branch" row, (field "goal" row, field "title" row, field "agent" row, field "agentTitle" row, field "worktree" row))) (source "branches" bodies) in
          let expected =
            List.concat
              (List.mapi
                 (fun index story ->
                   match story.launched with
                   | `Written -> []
                   | `Launched ->
                       let branch = "teaide/" ^ goal_key index in
                       (branch, (goal_key index, story.words, "", "", ".teaide/worktrees/" ^ goal_key index))
                       :: List.mapi (fun at title -> (branch ^ "-" ^ worker index at, (goal_key index, story.words, worker index at, title, ".teaide/worktrees/" ^ goal_key index ^ "-" ^ worker index at))) story.workers)
                 stories)
          in
          (List.sort compare listed = List.sort compare expected || Test.fail_reportf "listed %s" (String.concat ", " (List.map fst listed)))
          && List.for_all (fun (_, (goal, title, agent, agent_title, _)) -> title <> goal && (agent = "" || agent_title <> agent)) listed);
      Test.make ~name:"what an ended goal's agents asked waits no more; an open goal's open asks all wait, and nothing answered does" ~count ~print scenario
        (fun (stories, bodies) ->
          let waiting = List.sort compare (List.map (field "id") (source "decisions" bodies)) in
          let expected =
            List.sort compare
              (List.concat
                 (List.mapi
                    (fun index story ->
                      match story.ending with
                      | `Ended -> []
                      | `Running -> List.concat (List.mapi (fun at (_, _, answer) -> match answer with `Open -> [ goal_key index ^ "k" ^ string_of_int at ] | `Answered -> []) story.asks))
                    stories))
          in
          waiting = expected || Test.fail_reportf "waiting %s, expected %s" (String.concat "," waiting) (String.concat "," expected));
    ]
