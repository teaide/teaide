open Lwt.Syntax

(** Whether a schedule starts goals when they fall due. *)
type phase = Active | Paused

(** A goal that starts again every [every_minutes], at most [runs] times, as the log tells it. *)
type schedule = {
  id : string;
  text : string;
  every_minutes : int;
  runs : int option;
  created : float;
  firings : (float * Protocol.firing) list;  (** Newest first. *)
  phase : phase;
}

(** What a tool's argument holds, as its JSON Schema says. *)
type shape = Text | Whole | Items | One_of of string list

(** Where a schedule stands now: firing when due, waiting for its last goal, or done with its runs. *)
type standing = Due of float | Held of { goal : string; due : float } | Spent

let schedules events =
  let changed id change = List.map (fun (s : schedule) -> if s.id = id then change s else s) in
  List.fold_left
    (fun known (event : Protocol.event) ->
      match event.body with
      | Schedule_created { schedule = Schedule_id id; text; every_minutes; runs } ->
          known @ [ { id; text; every_minutes; runs; created = event.ts; firings = []; phase = Active } ]
      | Schedule_paused { schedule = Schedule_id id } -> changed id (fun s -> { s with phase = Paused }) known
      | Schedule_resumed { schedule = Schedule_id id } -> changed id (fun s -> { s with phase = Active }) known
      | Schedule_deleted { schedule = Schedule_id id } -> List.filter (fun (s : schedule) -> s.id <> id) known
      | Schedule_fired { schedule = Schedule_id id; firing } ->
          changed id (fun s -> { s with firings = (event.ts, firing) :: s.firings }) known
      | _ -> known)
    [] events

let standing events (s : schedule) =
  let running goal =
    List.find_map (fun (event : Protocol.event) -> match event.body with Goal_ended { goal = ended; _ } when ended = goal -> Some () | _ -> None) events
    |> Option.fold ~none:(Some goal) ~some:(fun () -> None)
  in
  let last = Option.fold ~none:s.created ~some:fst (List.nth_opt s.firings 0) in
  let due = last +. (60. *. float_of_int s.every_minutes) in
  match (s.runs, List.nth_opt s.firings 0) with
  | Some runs, _ when List.length s.firings >= runs -> Spent
  | _, Some (_, Started { goal }) ->
      Option.fold ~none:(Due due) ~some:(fun (Protocol.Goal_id key) -> Held { goal = key; due }) (running goal)
  | _, (Some (_, Refused _) | None) -> Due due

let time seconds =
  let t = Unix.gmtime seconds in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let failed code fields = `Assoc (("code", `String code) :: fields)

let problem (problem : Protocol.problem) =
  match
    Yojson.Safe.Util.(
      Protocol.inbound_to_json (Replied (Problem { problem })) |> member "reply" |> member "payload" |> member "problem")
  with
  | `Assoc (("tag", tag) :: fields) -> `Assoc (("code", tag) :: fields)
  | other -> failed "refused" [ ("problem", other) ]

let host log ~session ~project ~skills agents converse ~owner ~members hub =
  let rows key = Option.value ~default:`Null (List.assoc_opt key (Widgets.Rows.sources ~standing:(fun _ -> Widgets.Standing.Here) (Log.since log 0))) in
  let text key arguments = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let number key arguments =
    match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None
  in
  let needed key arguments found =
    Option.fold ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String key) ])) ~some:found (text key arguments)
  in
  let fire (s : schedule) =
    let firing : Protocol.firing =
      Result.fold ~ok:(fun goal -> Protocol.Started { goal }) ~error:(fun problem -> Protocol.Refused { problem }) (Agents.start agents ~where:Core_folder ~context:[] ~by:None s.text)
    in
    ignore (Log.append log ~session (Schedule_fired { schedule = Schedule_id s.id; firing }));
    firing
  in
  let described events (s : schedule) =
    let goal = function Protocol.Started { goal = Goal_id goal } -> `String goal | Refused _ -> `Null in
    `Assoc
      [
        ("id", `String s.id);
        ("text", `String s.text);
        ("every_minutes", `Int s.every_minutes);
        ("runs", Option.fold ~none:`Null ~some:(fun runs -> `Int runs) s.runs);
        ("fired", `Int (List.length s.firings));
        ( "state",
          `String
            (match (s.phase, standing events s) with
            | _, Spent -> "finished"
            | Paused, (Due _ | Held _) -> "paused"
            | Active, Held _ -> "waiting"
            | Active, Due _ -> "active") );
        ( "next",
          match (s.phase, standing events s) with
          | Active, (Due due | Held { due; _ }) -> `String (time due)
          | Paused, _ | Active, Spent -> `Null );
        ("last_goal", Option.fold ~none:`Null ~some:(fun (_, firing) -> goal firing) (List.nth_opt s.firings 0));
      ]
  in
  let schedule_named arguments found =
    needed "schedule" arguments (fun id ->
        let events = Log.since log 0 in
        Option.fold
          ~none:(Lwt.return_error (failed "unknown_schedule" [ ("schedule", `String id) ]))
          ~some:(fun s -> found events s)
          (List.find_opt (fun (s : schedule) -> s.id = id) (schedules events)))
  in
  let appended body answer =
    ignore (Log.append log ~session body);
    Lwt.return_ok answer
  in
  let object_of properties required =
    `Assoc
      [
        ("type", `String "object");
        ( "properties",
          `Assoc
            (List.map
               (fun (key, shape, about) ->
                 ( key,
                   `Assoc
                     (("description", `String about)
                     ::
                     (match shape with
                     | Text -> [ ("type", `String "string") ]
                     | Whole -> [ ("type", `String "integer") ]
                     | Items -> [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "object") ]) ]
                     | One_of choices -> [ ("type", `String "string"); ("enum", `List (List.map (fun choice -> `String choice) choices)) ])) ))
               properties) );
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let tool name about access properties required serve : Integration.Hub.served =
    { tool = { name; about; access; schema = object_of properties required; answer = None }; serve }
  in
  let goal_id = ("goal", Text, "A goal id, such as g12.") in
  let viewer_id = ("viewer", Text, "The viewer's id, which the shell keeps per browser.") in
  let context_argument =
    ( "context",
      Items,
      "What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, \
       first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: \
       commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, \
       tool, arguments} or {kind: goal, goal}." )
  in
  let by = match (owner : Chat.Author.t) with Person { name; _ } -> name | Assistant { model } -> model in
  let caller arguments =
    Result.to_option (Protocol.steerer_of_json (Yojson.Safe.Util.member "caller" arguments))
  in
  let steering arguments act =
    Option.fold
      ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String "caller") ]))
      ~some:(fun by -> Lwt.return (Result.map_error problem (act by)))
      (caller arguments)
  in
  let told : Agents.sent -> Yojson.Safe.t = function
    | Followed { goal = Goal_id goal; turn } -> `Assoc [ ("followed", `Assoc [ ("goal", `String goal); ("turn", `Int turn) ]) ]
    | Interjected { goal = Goal_id goal; interjection = Interjection_id interjection; entry } ->
        `Assoc
          [
            ( "interjected",
              `Assoc
                (("goal", `String goal)
                :: ("interjection", `String interjection)
                :: (match entry with Went_in -> [] | Queued place -> [ ("queued", `Int place) ])) );
          ]
    | Started { goal = Goal_id goal } -> `Assoc [ ("started", `Assoc [ ("goal", `String goal) ]) ]
    | Changed { goal = Goal_id goal; setting } -> `Assoc [ ("changed", `Assoc [ ("goal", `String goal); ("setting", Protocol.session_setting_to_json setting) ]) ]
    | Asked { goal = Goal_id goal; decision = Decision_id decision } -> `Assoc [ ("asked", `Assoc [ ("goal", `String goal); ("decision", `String decision) ]) ]
    | Elsewhere { goal = Goal_id goal } -> `Assoc [ ("elsewhere", `Assoc [ ("goal", `String goal) ]) ]
    | Questioned { goal = Goal_id goal; question } -> `Assoc [ ("questioned", `Assoc [ ("goal", `String goal); ("question", `String question) ]) ]
  in
  let marked arguments pin =
    match (text "goal" arguments, text "thread" arguments) with
    | Some goal, _ ->
        Agents.mark agents (Goal_session { goal = Goal_id goal }) pin;
        Lwt.return_ok (`Assoc [ ("goal", `String goal) ])
    | None, Some thread ->
        Agents.mark agents (Thread_session { conversation = Conversation_id thread }) pin;
        Lwt.return_ok (`Assoc [ ("thread", `String thread) ])
    | None, None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "goal or thread") ])
  in
  let resolved arguments found =
    Lwt.bind
      (match Assist.Context.parse (Yojson.Safe.Util.member "context" arguments) with
      | Error error -> Lwt.return_error error
      | Ok items -> Assist.Context.resolve ~project ~hub ~recall:(Converse.recall converse) log items)
      (function Ok context -> found context | Error (`Context error) -> Lwt.return_error (Assist.Context.json_of_error error))
  in
  let tag_of_kind kind = Yojson.Safe.Util.(to_string (member "tag" (Protocol.notice_kind_to_json kind))) in
  let questions events =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Question_asked { question = Question_id id as question; text; items; _ } ->
            let later = List.filter (fun (later : Protocol.event) -> later.seq > event.seq) events in
            let steps =
              List.filter_map
                (fun (later : Protocol.event) ->
                  match later.body with Question_step { question = asked; description; _ } when asked = question -> Some (`String description) | _ -> None)
                later
            in
            let settled =
              List.find_map
                (fun (later : Protocol.event) ->
                  match later.body with
                  | Question_answered { question = asked; answer; sources; tokens; _ } when asked = question ->
                      Some
                        [
                          ("state", `String "answered");
                          ("answer", `String answer);
                          ("sources", `List (List.map Protocol.citation_to_json sources));
                          ("tokens", `Int tokens);
                        ]
                  | Question_failed { question = asked; fault } when asked = question ->
                      Some [ ("state", `String "failed"); ("fault", Protocol.question_fault_to_json fault) ]
                  | _ -> None)
                later
            in
            Some
              (`Assoc
                ([
                   ("id", `String id);
                   ("text", `String text);
                   ("time", `String (time event.ts));
                   ("context", `List (List.map Protocol.context_item_to_json items));
                   ("steps", `List steps);
                 ]
                @ Option.value ~default:[ ("state", `String "asking") ] settled))
        | _ -> None)
      events
  in
  let walked = ref (0., []) in
  let rules arguments =
    let events = Log.since log 0 in
    let applied touching =
      List.map
        (fun (applied : Assist.Rules.applied) ->
          let given = Assist.Rules.to_protocol applied in
          `Assoc
            [
              ("path", `String given.path);
              ("scope", Protocol.rule_scope_to_json given.scope);
              ("reason", Protocol.rule_reason_to_json given.reason);
              ("fit", Protocol.fit_to_json given.fit);
              ("bytes", `Int (String.length applied.rule.body));
            ])
        (Assist.Rules.applying ~cap:Tuning.Caps.stock.rules ~touching (Assist.Rules.found ~project ~touching))
    in
    match (text "path" arguments, text "goal" arguments) with
    | Some path, _ -> Lwt.return_ok (`Assoc [ ("path", `String path); ("rules", `List (applied [ path ])) ])
    | None, Some goal -> (
        let agents =
          List.filter_map
            (fun (event : Protocol.event) ->
              match event.body with Agent_spawned { agent; goal = Goal_id owner; task; _ } when owner = goal -> Some (agent, task) | _ -> None)
            events
        in
        match agents with
        | [] -> Lwt.return_error (failed "unknown_goal" [ ("goal", `String goal) ])
        | _ :: _ ->
            Lwt.return_ok
              (`Assoc
                [
                  ("goal", `String goal);
                  ( "rules",
                    `List
                      (List.concat_map
                         (fun (Protocol.Agent_id id as agent, task) ->
                           List.map
                             (fun (given : Protocol.rule_applied) ->
                               `Assoc
                                 [
                                   ("agent", `String id);
                                   ("task", `String task);
                                   ("path", `String given.path);
                                   ("scope", Protocol.rule_scope_to_json given.scope);
                                   ("reason", Protocol.rule_reason_to_json given.reason);
                                   ("fit", Protocol.fit_to_json given.fit);
                                 ])
                             (Option.value ~default:[]
                                (List.fold_left
                                   (fun last (event : Protocol.event) ->
                                     match event.body with Agent_ruled { agent = ruled; rules } when ruled = agent -> Some rules | _ -> last)
                                   None events)))
                         agents) );
                ]))
    | None, None ->
        Lwt.return_ok
          (`Assoc
            [
              ( "rules",
                `List
                  (List.map
                     (fun (rule : Assist.Rules.t) ->
                       `Assoc
                         [
                           ("path", `String rule.path);
                           ("scope", Protocol.rule_scope_to_json (Assist.Rules.described rule));
                           ("bytes", `Int (String.length rule.body));
                         ])
                     (let now = Unix.gettimeofday () in
                      match !walked with
                      | stamp, found when now -. stamp < 5. -> found
                      | _ ->
                          let found = Assist.Rules.everywhere ~project in
                          walked := (now, found);
                          found)) );
            ])
  in

  let schedule_id = ("schedule", Text, "A schedule id, such as s40.") in
  let thread_id = ("thread", Text, "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN.") in
  let chat_goal = ("goal", Text, "A goal id, such as g12, for a goal's chat.") in
  let chatted arguments found =
    Option.fold
      ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String "goal or thread") ]))
      ~some:found
      (match (text "goal" arguments, text "thread" arguments) with
      | Some goal, _ -> Some (Protocol.Goal_session { goal = Goal_id goal })
      | None, Some thread -> Some (Protocol.Thread_session { conversation = Conversation_id thread })
      | None, None -> None)
  in
  let checked arguments found =
    chatted arguments (fun session -> Lwt.bind (Converse.checkout converse session) (Result.fold ~ok:found ~error:(fun refused -> Lwt.return_error (problem refused))))
  in
  let answered posting =
    Lwt.bind posting (function
      | Error refused -> Lwt.return_error (problem refused)
      | Ok ({ conversation = Conversation_id thread; turn; answer } : Converse.posted) ->
          Lwt.map
            (function
              | Ok ({ answer; sources; _ } : Agents.answered) ->
                  Ok
                    (`Assoc
                      [
                        ("thread", `String thread);
                        ("turn", `String turn);
                        ("answer", `String answer);
                        ("sources", `List (List.map Protocol.citation_to_json sources));
                      ])
              | Error fault -> Error (failed "question_failed" [ ("thread", `String thread); ("turn", `String turn); ("fault", Protocol.question_fault_to_json fault) ]))
            answer)
  in
  let setting arguments change =
    needed "thread" arguments (fun thread ->
        Lwt.map
          (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("thread", `String thread) ])) ~error:(fun refused -> Error (problem refused)))
          (Converse.set converse ~author:owner (Conversation_id thread) change))
  in
  let timeline arguments =
    needed "id" arguments (fun id ->
        let concerned = Hashtbl.create 8 in
        Hashtbl.replace concerned id ();
        let owned = [ "agent"; "diff"; "decision"; "consent" ] in
        let ids payload =
          List.filter_map
            (fun (key, value) ->
              match (key, value) with
              | ("agent" | "goal" | "diff" | "decision" | "consent" | "schedule"), `String id -> Some (key, id)
              | "asker", `Assoc [ ("tag", `String "agent"); ("value", `String id) ] -> Some ("agent", id)
              | "firing", `Assoc [ ("tag", `String "started"); ("goal", `String id) ] -> Some ("goal", id)
              | _ -> None)
            (match payload with `Assoc fields -> fields | _ -> [])
        in
        let flat payload =
          List.map
            (fun (key, value) ->
              ( key,
                match value with
                | `String _ | `Int _ | `Float _ | `Null -> value
                | `List items when key = "hunks" -> `String (String.concat ", " (List.map (fun hunk -> Yojson.Safe.Util.(to_string (member "file" hunk))) items))
                | other -> `String (Integration.Hub.clipped (Yojson.Safe.to_string other) 160) ))
            (match payload with `Assoc fields -> fields | _ -> [])
        in
        let rows =
          List.filter_map
            (fun (event : Protocol.event) ->
              let json = Protocol.event_to_json event in
              let kind = Yojson.Safe.Util.(to_string (member "kind" json)) and payload = Yojson.Safe.Util.member "payload" json in
              let found = ids payload in
              if List.exists (fun (_, id) -> Hashtbl.mem concerned id) found then begin
                List.iter (fun (key, id) -> if List.mem key owned || kind = "agent.spawned" && key = "agent" then Hashtbl.replace concerned id ()) found;
                Some (`Assoc ([ ("seq", `Int event.seq); ("time", `String (time event.ts)); ("kind", `String kind) ] @ flat payload))
              end
              else None)
            (Log.since log 0)
        in
        Lwt.return_ok (`Assoc [ ("id", `String id); ("events", `List rows) ]))
  in
  let wait arguments =
    needed "goal" arguments (fun goal ->
        let seconds = float_of_int (max 1 (min 600 (Option.value ~default:60 (number "seconds" arguments)))) in
        let deadline = Unix.gettimeofday () +. seconds in
        let looked () =
          let goals = match rows "goals" with `List goals -> goals | _ -> [] in
          let agents_of = match rows "agents" with `List agents -> agents | _ -> [] in
          let mine = List.filter_map Yojson.Safe.Util.(fun a -> if to_string (member "goal" a) = goal then Some (to_string (member "id" a)) else None) agents_of in
          let waiting =
            List.filter Yojson.Safe.Util.(fun w -> List.mem (to_string (member "agent" w)) mine) (match rows "decisions" with `List all -> all | _ -> [])
          in
          Option.map
            (fun found ->
              let ended = Yojson.Safe.Util.(to_string (member "ended" found)) in
              (found, ended, waiting))
            (List.find_opt Yojson.Safe.Util.(fun g -> to_string (member "id" g) = goal) goals)
        in
        let rec watch () =
          let last = Log.last log in
          match looked () with
          | None -> Lwt.return_error (failed "unknown_goal" [ ("goal", `String goal) ])
          | Some (found, ended, waiting) -> (
              let answer outcome = Lwt.return_ok (`Assoc [ ("goal", found); ("outcome", `String outcome); ("waiting", `List waiting) ]) in
              match (ended, waiting) with
              | "", [] when Unix.gettimeofday () < deadline ->
                  let* () = Lwt.pick [ Lwt.map ignore (Log.after log last); Lwt_unix.sleep (deadline -. Unix.gettimeofday ()) ] in
                  watch ()
              | "", [] -> answer "running"
              | "", _ :: _ -> answer "needs_you"
              | _, _ -> answer "ended")
        in
        watch ())
  in
  let usage _ =
    let events = Log.since log 0 in
    let models =
      List.filter_map
        (fun (event : Protocol.event) -> match event.body with Goal_launched { goal = Goal_id goal; model; _ } -> Some (goal, model) | _ -> None)
        events
    in
    let goals = match rows "goals" with `List goals -> goals | _ -> [] in
    let total = List.fold_left (fun sum g -> sum + Yojson.Safe.Util.(to_int (member "tokens" g))) 0 goals in
    Lwt.return_ok
      (`Assoc
        [
          ("tokens", `Int total);
          ( "goals",
            `List
              (List.map
                 Yojson.Safe.Util.(
                   fun g ->
                     let id = to_string (member "id" g) and tokens = to_int (member "tokens" g) and budget = to_int (member "budget" g) in
                     `Assoc
                       [
                         ("id", `String id);
                         ("text", member "text" g);
                         ("model", Option.fold ~none:`Null ~some:(fun model -> `String model) (List.assoc_opt id models));
                         ("tokens", `Int tokens);
                         ("budget", `Int budget);
                         ("percent", `Int (if budget > 0 then tokens * 100 / budget else 0));
                       ])
                 goals) );
        ])
  in
  let tools =
    [
      tool "goals" "Every goal: its text, agents, how many are done or failed, the tokens spent, its budget and whether it ended." Integration.Client.Reads []
        [] (fun _ -> Lwt.return_ok (`Assoc [ ("goals", rows "goals") ]));
      tool "agents" "Every agent, or only those of one goal: its task, state, current step and tokens." Integration.Client.Reads
        [ ("goal", Text, "Only the agents of this goal.") ] [] (fun arguments ->
          let all = match rows "agents" with `List agents -> agents | _ -> [] in
          Lwt.return_ok
            (`Assoc
              [
                ( "agents",
                  `List
                    (Option.fold ~none:all
                       ~some:(fun goal -> List.filter Yojson.Safe.Util.(fun a -> to_string (member "goal" a) = goal) all)
                       (text "goal" arguments)) );
              ]));
      tool "waiting" "What waits for the person in the review queue: questions, diffs, consents and merge conflicts." Integration.Client.Reads [] []
        (fun _ -> Lwt.return_ok (`Assoc [ ("waiting", rows "decisions") ]));
      tool "timeline" "The log of one agent or goal: steps, files touched, questions, diffs, consents, merges and how it ended." Integration.Client.Reads
        [ ("id", Text, "An agent id (a3) or a goal id (g1).") ] [ "id" ] timeline;
      tool "usage" "Tokens spent: in total and per goal, against each goal's budget, with the model that ran it." Integration.Client.Reads [] [] usage;
      tool "wait" "Waits until a goal ends or something of it waits for the person, at most the given seconds." Integration.Client.Reads
        [ goal_id; ("seconds", Whole, "How long to wait, 1 to 600; 60 by default.") ] [ "goal" ] wait;
      tool "start_goal" "Starts a goal: a planner splits it into parts and an agent per part works in its own worktree." Integration.Client.Changes
        [ ("text", Text, "What the agents should do."); context_argument ] [ "text" ] (fun arguments ->
          needed "text" arguments (fun text ->
              resolved arguments (fun context ->
                  Lwt.return
                    (Result.fold
                       ~ok:(fun (Protocol.Goal_id goal) -> Ok (`Assoc [ ("goal", `String goal) ]))
                       ~error:(fun refused -> Error (problem refused))
                       (Agents.start agents ~where:Core_folder ~context ~by:(caller arguments) text)))));
      tool "summon" "Shows, hides or moves a panel of TeaIDE by its name, as the start prompt does (show integrations, покажи интеграции); other words start nothing and answer not_a_summon."
        Integration.Client.Changes
        [ ("text", Text, "The words.") ]
        [ "text" ]
        (fun arguments ->
          needed "text" arguments (fun text ->
              Lwt.return
                (Option.fold
                   ~none:(Error (failed "not_a_summon" []))
                   ~some:(Result.fold ~ok:(fun (Protocol.Goal_id goal) -> Ok (`Assoc [ ("goal", `String goal) ])) ~error:(fun refused -> Error (problem refused)))
                   (Agents.summon agents ~by:(caller arguments) text))));
      tool "ask" "Answers a question about the project from a read-only session, as the first turn of a new thread: it reads and searches, changes nothing and starts no goal."
        Integration.Client.Changes
        [ ("question", Text, "What to find out about the project."); context_argument ]
        [ "question" ]
        (fun arguments ->
          needed "question" arguments (fun question ->
              answered (Converse.ask converse ~author:owner ~context:(Yojson.Safe.Util.member "context" arguments) question)));
      tool "reply" "Follows up in a thread: the earlier turns, newest kept, go to a new read-only session that answers."
        Integration.Client.Changes
        [ thread_id; ("text", Text, "The follow-up."); context_argument ]
        [ "thread"; "text" ]
        (fun arguments ->
          needed "thread" arguments (fun thread ->
              needed "text" arguments (fun text ->
                  answered
                    (Converse.reply converse ~author:owner ~context:(Yojson.Safe.Util.member "context" arguments) (Conversation_id thread) text))));
      tool "threads" "Ask threads, newest first: title, who started and wrote in each, the worktree and branch each started on and the agent worktrees linked to it, turns, whether pinned, archived or shared, and every worktree with threads."
        Integration.Client.Reads
        [
          ("query", Text, "Words every listed thread contains.");
          ("state", One_of [ "current"; "pinned"; "archived"; "shared"; "all" ], "Which threads: current (the default, pinned first), pinned, archived, shared or all.");
          ("limit", Whole, "At most this many; 50 by default.");
          ("worktree", Text, "Only threads started in or linked to this worktree, relative to the main checkout: . or .teaide/worktrees/g3-a5.");
          ("branch", Text, "Only threads started on or linked to this branch, such as main or teaide/g3-a5.");
        ]
        []
        (fun arguments ->
          match
            List.assoc_opt (Option.value ~default:"current" (text "state" arguments))
              [ ("current", Converse.Current); ("pinned", Pinned); ("archived", Archived); ("shared", Shared); ("all", All) ]
          with
          | Some listing ->
              let given key = Option.bind (text key arguments) (fun value -> match String.trim value with "" -> None | value -> Some value) in
              Lwt.return_ok
                (Converse.listed converse
                   {
                     query = text "query" arguments;
                     listing;
                     worktree = given "worktree";
                     branch = given "branch";
                     limit = Option.value ~default:50 (number "limit" arguments);
                   })
          | None -> Lwt.return_error (failed "unknown_state" [ ("state", Yojson.Safe.Util.member "state" arguments) ]));
      tool "chats" "Every goal and Ask thread as one chat, newest first: its session, title, and where it stands (needs you with the decision it waits on, working with its current step, done, failed or idle), and its place: the project and the checkout its next turns run in, and how it was filed. A goal started from a thread is that thread's."
        Integration.Client.Reads [] [] (fun _ -> Lwt.map Result.ok (Converse.chat_rows converse));
      tool "projects" "The projects of this machine a chat can be in, each with its checkouts: this one, General, and every project opened here; each checkout with its branch or commit and whether TeaIDE made it for a chat or it is the person's."
        Integration.Client.Reads [] [] (fun _ -> Lwt.map Result.ok (Converse.projects converse));
      tool "window" "Every project's chats on this machine for one window, as [chats] lists them: this project's, the other projects' as their cores last listed them, each chat once, in the project it was last filed into."
        Integration.Client.Reads [] [] (fun _ -> Lwt.map Result.ok (Converse.window converse));
      tool "chat" "One chat's thread: where it stands and, in order, the person's words, the finished steps, the answers, the widgets made."
        Integration.Client.Reads [ chat_goal; thread_id ] []
        (fun arguments -> chatted arguments (fun session -> Lwt.map (Result.map_error problem) (Converse.chat converse session)));
      tool "changes" "What one chat's agents changed, file by file: each file's diff, whether it was added, modified or deleted, its text before and after, and whether the person accepted it, discarded it or has not decided yet; and whether the chat's edits on disk are reviewed file by file or trusted (asked, file_by_file, trusted_chat, trusted_all)."
        Integration.Client.Reads [ chat_goal; thread_id ] []
        (fun arguments -> chatted arguments (fun session -> Lwt.return (Result.map_error problem (Converse.changes converse session))));
      tool "chat_tree" "Every file of the checkout one chat works in, as git sees it, with the files its agents added, and their folders: each with its path, name, depth and kind, a folder right before what it holds."
        Integration.Client.Reads [ chat_goal; thread_id ] []
        (fun arguments -> checked arguments (fun files -> Lwt.return_ok (Protocol.chat_tree_to_json (Chat_files.tree files))));
      tool "chat_subjects"
        "The Chat API's subjects (docs/apps.md, llms.txt § Chat API): what each chat line is about, as a widget that claims it in app.json receives it, with each field and the line that carries it."
        Integration.Client.Reads [] []
        (fun _ ->
          Lwt.return_ok
            (`List
               (List.map
                  (fun kind ->
                    `Assoc
                      [
                        ("tag", `String (Chat_api.Subject.kind_to_string kind));
                        ("line", `String (Chat_api.Subject.line kind));
                        ("fields", `Assoc (List.map (fun (name, about) -> (name, `String about)) (Chat_api.Subject.fields kind)));
                      ])
                  Chat_api.Subject.kinds)));
      tool "chat_sample"
        "A real subject of one kind from the person's chats, the newest first, as a widget receives it: put it in a replay test's feed of chat.opened."
        Integration.Client.Reads
        [ ("subject", One_of (List.map Chat_api.Subject.kind_to_string Chat_api.Subject.kinds), "The subject's tag, such as file.changed.") ]
        [ "subject" ]
        (fun arguments ->
          needed "subject" arguments (fun text ->
              Option.fold
                ~none:(Lwt.return_error (failed "unknown_subject" [ ("subject", `String text) ]))
                ~some:(fun kind ->
                  let* rows = Converse.chat_rows converse in
                  let sessions =
                    List.filter_map
                      (fun row -> Result.to_option (Result.map (fun (row : Protocol.chat_row) -> row.session) (Protocol.chat_row_of_json row)))
                      (match Yojson.Safe.Util.member "chats" rows with `List rows -> rows | _ -> [])
                  in
                  let rec sampled = function
                    | [] -> Lwt.return_error (failed "no_sample" [ ("subject", `String text) ])
                    | session :: rest -> (
                        let* thread = Converse.chat converse session in
                        let changes =
                          Result.fold ~error:(fun _ -> []) ~ok:(fun (changes : Protocol.chat_changes) -> changes.files)
                            (Result.bind (Result.map_error (fun _ -> ()) (Converse.changes converse session)) (fun json -> Result.map_error (fun _ -> ()) (Protocol.chat_changes_of_json json)))
                        in
                        match Result.bind (Result.map_error (fun _ -> ()) thread) (fun json -> Result.map_error (fun _ -> ()) (Protocol.chat_thread_of_json json)) with
                        | Error () -> sampled rest
                        | Ok (thread : Protocol.chat_thread) ->
                            let checkout = Option.fold ~none:"" ~some:(fun (place : Protocol.chat_location) -> place.checkout.path) thread.place in
                            Option.fold ~none:(sampled rest)
                              ~some:(fun subject -> Lwt.return_ok (Protocol.chat_subject_to_json subject))
                              (List.find_opt
                                 (fun subject -> Chat_api.Subject.kind subject = kind)
                                 (List.concat_map (Chat_api.Subject.of_entry ~checkout ~changes) (List.rev thread.entries))))
                  in
                  sampled sessions)
                (Chat_api.Subject.kind_of_string text)));
      tool "chat_file" "The text of one file of the checkout one chat works in, as it is on disk."
        Integration.Client.Reads
        [ chat_goal; thread_id; ("path", Text, "The file's path inside the checkout.") ]
        [ "path" ]
        (fun arguments ->
          needed "path" arguments (fun path ->
              checked arguments (fun files -> Lwt.return (Result.fold ~ok:(fun file -> Ok (Protocol.chat_file_to_json file)) ~error:(fun refused -> Error (problem refused)) (Chat_files.read files path)))));
      tool "chat_search" "Searches the files of the checkout one chat works in, with the changes its agents made and the person has not discarded read in place of the files on disk: the lines found with their file and line, at most the limit, and how many more."
        Integration.Client.Reads
        [ chat_goal; thread_id; ("query", Text, "The text or name to find."); ("limit", Whole, "How many lines at most, 1 to 200; 40 by default.") ]
        [ "query" ]
        (fun arguments ->
          Result.fold ~error:Lwt.return_error
            ~ok:(fun asked ->
              checked arguments (fun files ->
                  Lwt.map
                    (fun (searched : Code.Search.t) ->
                      Ok
                        (Protocol.chat_hits_to_json
                           {
                             hits = List.map (fun (hit : Code.Search.hit) : Protocol.chat_hit -> { file = hit.path; line = hit.line; snippet = hit.snippet }) searched.hits;
                             more = searched.more;
                           }))
                    (Agents.found agents ~root:(Chat_files.root files) ~staged:(Chat_files.staged files) asked)))
            (Code.Tool.asked arguments));
      tool "thread" "One thread: every turn with its author, the answers with their sources, what is being answered now, and its settings; or the threads a commit names in its TeaIDE-Thread trailers."
        Integration.Client.Reads
        [ thread_id; ("commit", Text, "A commit whose TeaIDE-Thread trailers name threads.") ]
        []
        (fun arguments ->
          match (text "thread" arguments, text "commit" arguments) with
          | Some thread, _ -> Lwt.return (Result.map_error problem (Converse.shown converse (Conversation_id thread)))
          | None, Some commit -> Lwt.map Result.ok (Converse.cited converse ~commit)
          | None, None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "thread") ]));
      tool "fork" "Starts a new thread from another at one of its turns: the turns up to it are copied, the original stays as it is."
        Integration.Client.Changes
        [ thread_id; ("turn", Text, "The turn to fork at, from thread.") ]
        [ "thread"; "turn" ]
        (fun arguments ->
          needed "thread" arguments (fun thread ->
              needed "turn" arguments (fun turn ->
                  Lwt.return
                    (Result.fold
                       ~ok:(fun (Protocol.Conversation_id id) -> Ok (`Assoc [ ("thread", `String id) ]))
                       ~error:(fun refused -> Error (problem refused))
                       (Converse.fork converse ~author:owner (Conversation_id thread) ~turn)))));
      tool "rename" "Gives a thread a title." Integration.Client.Changes [ thread_id; ("title", Text, "The new title.") ] [ "thread"; "title" ] (fun arguments ->
          needed "title" arguments (fun title -> setting arguments (Set_title { title })));
      tool "pin" "Pins a thread to the top of the list on this checkout." Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments ->
          setting arguments Set_pinned);
      tool "unpin" "Unpins a thread." Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments -> setting arguments Set_unpinned);
      tool "archive" "Archives a thread on this checkout: it leaves the current list and stays searchable." Integration.Client.Changes [ thread_id ] [ "thread" ]
        (fun arguments -> setting arguments Set_archived);
      tool "restore" "Brings an archived thread back to the current list." Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments ->
          setting arguments Set_restored);
      tool "share" "Shares a thread: it is written to .teaide/threads/ for git, with known secrets redacted; refused while anything token-shaped remains."
        Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments -> setting arguments Set_shared);
      tool "unshare" "Makes a thread private again and removes its file from .teaide/threads/; copies others already pulled stay theirs."
        Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments -> setting arguments Set_private);
      tool "delete" "Deletes a thread. The person who started it deletes it everywhere it is shared; anyone else only hides it on this checkout."
        Integration.Client.Changes [ thread_id ] [ "thread" ] (fun arguments -> setting arguments Set_deleted);
      tool "export" "A thread as a Markdown document." Integration.Client.Reads [ thread_id ] [ "thread" ] (fun arguments ->
          needed "thread" arguments (fun thread -> Lwt.return (Result.map_error problem (Converse.exported converse (Conversation_id thread)))));
      tool "skills" "Every skill agents can read: its name, description, where it comes from and its files; the skills a later place hides; folders that are not skills and why."
        Integration.Client.Reads [] [] (fun _ ->
          let catalog = Skills.Catalog.discover skills in
          let described (skill : Skills.Skill.t) =
            [ ("name", `String (Skills.Skill.name skill)); ("source", `String (Skills.Skill.Source.to_string skill.source)) ]
          in
          Lwt.return_ok
            (`Assoc
              [
                ( "skills",
                  `List
                    (List.map
                       (fun (skill : Skills.Skill.t) ->
                         `Assoc
                           (described skill
                           @ [
                               ("description", `String skill.manifest.description);
                               ("globs", `List (List.map (fun glob -> `String (Assist.Glob.text glob)) skill.manifest.globs));
                               ("files", `List (List.map (fun path -> `String path) (Skills.Skill.files skill)));
                             ]))
                       (Skills.Catalog.skills catalog)) );
                ("hidden", `List (List.map (fun skill -> `Assoc (described skill)) (Skills.Catalog.hidden catalog)));
                ( "rejected",
                  `List
                    (List.map
                       (fun (rejected : Skills.Catalog.rejected) ->
                         `Assoc
                           [
                             ("source", `String (Skills.Skill.Source.to_string rejected.source));
                             ("folder", `String (Filename.basename rejected.folder));
                             ( "error",
                               `String
                                 (match rejected.error with
                                 | Unreadable _ -> "no readable SKILL.md"
                                 | Misnamed { folder; name } -> Printf.sprintf "the folder %s holds the skill %s; name them alike" folder name
                                 | Invalid No_front_matter -> "SKILL.md does not start with a --- line"
                                 | Invalid Unterminated -> "no --- line closes the front matter"
                                 | Invalid (Not_a_key line) -> "a front matter line is not key: value: " ^ line
                                 | Invalid (Repeated key) -> "the key " ^ key ^ " is given twice"
                                 | Invalid (Missing key) -> "the front matter has no " ^ key
                                 | Invalid (Bad_name name) -> "the name " ^ name ^ " is not lowercase words joined by hyphens, at most 64 characters"
                                 | Invalid (Long_description bytes) -> Printf.sprintf "the description is %d bytes, more than 1024" bytes
                                 | Invalid (Bad_glob glob) -> "the glob " ^ glob ^ " does not parse") );
                           ])
                       (Skills.Catalog.rejected catalog)) );
              ]));
      tool "skill" "One skill to read before the work it describes: its SKILL.md text and the files beside it, which skill_file reads."
        Integration.Client.Reads
        [ ("name", Text, "The skill's name, such as carbon-design.") ]
        [ "name" ]
        (fun arguments ->
          needed "name" arguments (fun name ->
              let catalog = Skills.Catalog.discover skills in
              Lwt.return
                (Option.fold
                   ~none:(Error (failed "unknown_skill" [ ("name", `String name); ("known", `List (List.map (fun skill -> `String (Skills.Skill.name skill)) (Skills.Catalog.skills catalog))) ]))
                   ~some:(fun (skill : Skills.Skill.t) ->
                     Ok
                       (`Assoc
                         [
                           ("name", `String name);
                           ("source", `String (Skills.Skill.Source.to_string skill.source));
                           ("description", `String skill.manifest.description);
                           ("text", `String skill.body);
                           ("files", `List (List.map (fun path -> `String path) (Skills.Skill.files skill)));
                         ]))
                   (Skills.Catalog.find catalog name))));
      tool "skill_file" "A file of a skill, by its path inside the skill's folder, such as reference/tokens.md. Text only; nothing outside the skill's folder."
        Integration.Client.Reads
        [ ("name", Text, "The skill's name."); ("path", Text, "The file's path inside the skill, as skill lists it.") ]
        [ "name"; "path" ]
        (fun arguments ->
          needed "name" arguments (fun name ->
              needed "path" arguments (fun path ->
                  Lwt.return
                    (Option.fold
                       ~none:(Error (failed "unknown_skill" [ ("name", `String name) ]))
                       ~some:(fun skill ->
                         Result.fold
                           ~ok:(fun text -> Ok (`Assoc [ ("name", `String name); ("path", `String path); ("text", `String text) ]))
                           ~error:(fun (`Skill_file error) ->
                             Error
                               (match (error : Skills.Skill.file_error) with
                               | Outside asked -> failed "outside_skill" [ ("path", `String asked) ]
                               | Absent asked -> failed "no_such_file" [ ("path", `String asked) ]
                               | Not_text asked -> failed "not_text" [ ("path", `String asked) ]
                               | Too_large { path; bytes } -> failed "too_large" [ ("path", `String path); ("bytes", `Int bytes) ]))
                           (Skills.Skill.file skill path))
                       (Skills.Catalog.find (Skills.Catalog.discover skills) name)))));
      tool "questions" "Every question asked in Ask mode: its text, context, steps, and the answer with its sources or why it failed."
        Integration.Client.Reads [] [] (fun _ -> Lwt.return_ok (`Assoc [ ("questions", `List (questions (Log.since log 0))) ]));
      tool "rules" "Which project rules apply, and why: to a path, to the agents of a goal, or every rule in the project."
        Integration.Client.Reads
        [ ("path", Text, "A file, such as app/api/posts/route.ts."); goal_id ]
        [] rules;
      tool "notifications" "What the person heard about: questions, consents, diffs, conflicts, agents finishing or failing, goals ending, answers."
        Integration.Client.Reads
        [ viewer_id ]
        [] (fun arguments ->
          let events = Log.since log 0 in
          let feed = Assist.Notice.feed events in
          let state = Assist.Viewer.fold ~viewer:(Option.value ~default:"" (text "viewer" arguments)) events in
          Lwt.return_ok
            (`Assoc
              [
                ("notifications", Assist.Notice.json events feed);
                ("unread", `Int (List.length (Assist.Viewer.unread state feed)));
                ("seen", `Int state.seen);
              ]));
      tool "viewer" "What one viewer chose: Ask or Goal in the command line, which notices reach them, and how far they read."
        Integration.Client.Reads [ viewer_id ] [ "viewer" ] (fun arguments ->
          needed "viewer" arguments (fun viewer -> Lwt.return_ok (Assist.Viewer.json (Assist.Viewer.fold ~viewer (Log.since log 0)))));
      tool "notify" "Turns one kind of notice on or off for a viewer." Integration.Client.Changes
        [ viewer_id; ("kind", One_of (List.map tag_of_kind Assist.Notice.kinds), "The kind of notice."); ("choice", One_of [ "on"; "off" ], "on or off.") ]
        [ "viewer"; "kind"; "choice" ]
        (fun arguments ->
          needed "viewer" arguments (fun viewer ->
              needed "kind" arguments (fun written ->
                  needed "choice" arguments (fun choice ->
                      match
                        ( List.find_opt (fun kind -> tag_of_kind kind = written) Assist.Notice.kinds,
                          match choice with "on" -> Some Protocol.Notify_on | "off" -> Some Protocol.Notify_off | _ -> None )
                      with
                      | Some kind, Some choice ->
                          appended (Viewer_set { viewer; setting = Set_notify { kind; choice } }) (Assist.Viewer.json (Assist.Viewer.fold ~viewer (Log.since log 0)))
                      | None, _ -> Lwt.return_error (failed "unknown_kind" [ ("kind", `String written) ])
                      | _, None -> Lwt.return_error (failed "unknown_choice" [ ("choice", `String choice) ])))));
      tool "mark_read" "Marks the notices up to a sequence number as read for a viewer." Integration.Client.Changes
        [ viewer_id; ("seq", Whole, "The newest notice read.") ] [ "viewer"; "seq" ] (fun arguments ->
          needed "viewer" arguments (fun viewer ->
              match number "seq" arguments with
              | Some seq -> appended (Viewer_set { viewer; setting = Set_seen { seq } }) (`Assoc [ ("seen", `Int seq) ])
              | None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "seq") ])));
      tool "set_mode" "Chooses whether a viewer's command line asks questions or starts goals." Integration.Client.Changes
        [ viewer_id; ("mode", One_of [ "goal"; "ask" ], "goal or ask.") ] [ "viewer"; "mode" ] (fun arguments ->
          needed "viewer" arguments (fun viewer ->
              needed "mode" arguments (fun written ->
                  match written with
                  | "goal" -> appended (Viewer_set { viewer; setting = Set_mode { mode = Goal_mode } }) (`Assoc [ ("mode", `String written) ])
                  | "ask" -> appended (Viewer_set { viewer; setting = Set_mode { mode = Ask_mode } }) (`Assoc [ ("mode", `String written) ])
                  | other -> Lwt.return_error (failed "unknown_mode" [ ("mode", `String other) ]))));
      tool "sessions" "Every goal and Ask thread as a session to go on with, pinned first, then the newest: its title, kind, where it stands (running, needs-you, done, failed, stopped), its turns and whether it is pinned."
        Integration.Client.Reads
        [ ("query", Text, "Words every listed session's title contains.") ]
        []
        (fun arguments ->
          let all = match rows "sessions" with `List sessions -> sessions | _ -> [] in
          let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.lowercase_ascii (Option.value ~default:"" (text "query" arguments)))) in
          let within title word =
            let n = String.length word in
            let rec at i = i + n <= String.length title && (String.sub title i n = word || at (i + 1)) in
            at 0
          in
          Lwt.return_ok
            (`Assoc
              [
                ( "sessions",
                  `List
                    (List.filter
                       (fun session ->
                         let title = String.lowercase_ascii (Yojson.Safe.Util.(to_string (member "title" session))) in
                         List.for_all (within title) words)
                       all) );
              ]));
      tool "session" "One goal's session: where it stands, its turns, the settings it runs with (model, budget, what runs without asking, where its work lands) and the change an undo takes back."
        Integration.Client.Reads [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal -> Lwt.return (Result.map_error problem (Agents.session agents (Goal_id goal)))));
      tool "send" "Sends the person's words to a session: a follow-up to a goal (or, @title first, to one of its agents) that goes on with its target, place, branch and worktree after any ending; or a change of its settings in plain words, such as use a cheaper model, raise the budget to 2M, let it run tests without asking."
        Integration.Client.Changes
        [
          goal_id;
          ("agent", Text, "An agent id, such as a3, to send it to that agent.");
          ("text", Text, "The person's words.");
          ("keep", One_of [ "here" ], "here: follow up even when the words ask for another kind of work than the session's; left out, such words start nothing and answer elsewhere.");
          context_argument;
        ]
        [ "text" ]
        (fun arguments ->
          needed "text" arguments (fun words ->
              resolved arguments (fun context ->
                  let to_ =
                    match (text "agent" arguments, text "goal" arguments) with
                    | Some agent, _ -> Some (Agents.Agent (Agent_id agent))
                    | None, Some goal -> Some (Agents.Goal (Goal_id goal))
                    | None, None -> None
                  in
                  Option.fold
                    ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String "goal or agent") ]))
                    ~some:(fun to_ ->
                      match
                        Agents.send agents ~by ~author:(caller arguments) ~context ~to_
                          ~mixed:(match text "keep" arguments with Some "here" -> Agents.Keep_here | Some _ | None -> Offer_new)
                          words
                      with
                      | Error refused -> Lwt.return_error (problem refused)
                      | Ok (Questioned { goal = Goal_id goal; question }) ->
                          let items = match Yojson.Safe.Util.member "context" arguments with `List items -> items | _ -> [] in
                          Lwt.map
                            (function
                              | Error refused -> Error (problem refused)
                              | Ok ({ conversation = Conversation_id thread; turn; _ } : Converse.posted) ->
                                  Ok (`Assoc [ ("questioned", `Assoc [ ("goal", `String goal); ("question", `String question); ("thread", `String thread); ("turn", `String turn) ]) ]))
                            (Converse.ask converse ~author:owner ~context:(`List (items @ [ `Assoc [ ("kind", `String "goal"); ("goal", `String goal) ] ])) question)
                      | Ok sent -> Lwt.return_ok (told sent))
                    to_)));
      tool "take_wheel" "Takes the wheel of a running goal: the caller's words then go straight to its agents, and others' wait for the caller to let them in."
        Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              steering arguments (fun by -> Result.map (fun () -> `Assoc [ ("goal", `String goal) ]) (Agents.take_wheel agents (Goal_id goal) ~by))));
      tool "hand_wheel" "Hands the wheel of a running goal, which the caller holds, to a member with the steer right, here or not: it waits in their name until they arrive."
        Integration.Client.Changes
        [ goal_id; ("person", Text, "The person's handle on the roster."); ("name", Text, "The person's name; the roster's is the one journaled.") ]
        [ "goal"; "person" ]
        (fun arguments ->
          needed "goal" arguments (fun goal ->
              needed "person" arguments (fun person ->
                  steering arguments (fun by ->
                      Result.bind
                        (Option.to_result ~none:(Protocol.Not_a_steerer { person })
                           (List.find_opt (fun (member : Widgets.Host.member) -> member.handle = person && List.mem "steer" member.rights) (members ())))
                        (fun (member : Widgets.Host.member) ->
                          Result.map
                            (fun () -> `Assoc [ ("goal", `String goal); ("holder", `String person) ])
                            (Agents.hand_wheel agents (Goal_id goal) ~by { person; name = member.name }))))));
      tool "let_in" "Lets a waiting interjection in to the running agent; only the person at the wheel lets words in."
        Integration.Client.Changes [ ("interjection", Text, "An interjection id, such as i42.") ] [ "interjection" ] (fun arguments ->
          needed "interjection" arguments (fun interjection ->
              steering arguments (fun by ->
                  Result.map (fun () -> `Assoc [ ("interjection", `String interjection) ]) (Agents.let_in agents ~by (Interjection_id interjection)))));
      tool "instruct" "Turns a comment on a change's line into an instruction to the agent that wrote the change: into the wheel's queue while its goal runs, else a follow-up."
        Integration.Client.Changes [ ("comment", Text, "A comment id.") ] [ "comment" ] (fun arguments ->
          needed "comment" arguments (fun comment ->
              steering arguments (fun by -> Result.map told (Agents.instruct agents ~by (Comment_id comment)))));
      tool "hand_off" "Hands an agent's work to a new agent of the same goal, with what the first one was given and did, and the model named if any."
        Integration.Client.Changes
        [ ("agent", Text, "The agent whose work goes on, such as a3."); ("text", Text, "What the new agent should do next."); ("model", Text, "The model the new agent runs on.") ]
        [ "agent" ]
        (fun arguments ->
          needed "agent" arguments (fun agent ->
              Lwt.return
                (Result.fold ~ok:(fun sent -> Ok (told sent)) ~error:(fun refused -> Error (problem refused))
                   (Agents.hand_off agents ~context:[] (Agent_id agent) ~model:(text "model" arguments)
                      (Option.value ~default:"Go on with this task from where it stands." (text "text" arguments))))));
      tool "rewind" "Takes back a session's latest follow-up once it ended: the changes it merged leave the goal's branch, a widget it changed goes back to how it was, and its conversation leaves the session."
        Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              Lwt.map
                (Result.fold ~ok:(fun turn -> Ok (`Assoc [ ("goal", `String goal); ("turn", `Int turn) ])) ~error:(fun refused -> Error (problem refused)))
                (Agents.rewind agents (Goal_id goal))));
      tool "set" "Changes one setting of a session, journaled and undoable: model (\"\" for the project's), budget, allow (the terminal commands that run without asking), tools (integration.tool or integration.* that run without asking), or place. Letting more run without asking waits for the person's yes."
        Integration.Client.Changes
        [
          goal_id;
          ("model", Text, "A model's name, or \"\" for the project's own.");
          ("budget", Whole, "The token budget of each turn.");
          ("allow", Items, "Every terminal command, by prefix, that runs without asking.");
          ("tools", Items, "Every integration tool, as integration.tool or integration.*, that runs without asking.");
          ("place", One_of [ "personal"; "shared" ], "Where a workspace goal's work lands.");
        ]
        [ "goal" ]
        (fun arguments ->
          needed "goal" arguments (fun goal ->
              let goal = Protocol.Goal_id goal in
              let listed key json = Option.map (List.filter_map Yojson.Safe.Util.to_string_option) Yojson.Safe.Util.(to_option to_list (member key json)) in
              let current = Yojson.Safe.Util.member "settings" (Result.fold ~ok:Fun.id ~error:(fun _ -> `Null) (Agents.session agents goal)) in
              let kept key = Option.value ~default:(Option.value ~default:[] (listed key current)) (listed key arguments) in
              let setting : Protocol.session_setting option =
                match (text "model" arguments, number "budget" arguments, (listed "allow" arguments, listed "tools" arguments), text "place" arguments) with
                | Some "", _, _, _ -> Some (Uses_model { model = None })
                | Some model, _, _, _ -> Some (Uses_model { model = Some model })
                | None, Some budget, _, _ -> Some (Spends_up_to { budget })
                | None, None, (Some _, _ | _, Some _), _ -> Some (Runs_freely { commands = kept "allow"; tools = kept "tools" })
                | None, None, (None, None), Some "shared" -> Some (Lands_in { place = Shared })
                | None, None, (None, None), Some _ -> Some (Lands_in { place = Personal })
                | None, None, (None, None), None -> None
              in
              Lwt.return
                (Option.fold
                   ~none:(Error (failed "missing_argument" [ ("argument", `String "model, budget, allow, tools or place") ]))
                   ~some:(fun setting -> Result.fold ~ok:(fun sent -> Ok (told sent)) ~error:(fun refused -> Error (problem refused)) (Agents.set agents ~by goal setting))
                   setting)));
      tool "undo_setting" "Takes back the newest change of a session's settings." Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              Lwt.return
                (Result.fold
                   ~ok:(fun setting -> Ok (`Assoc [ ("goal", `String goal); ("undone", Protocol.session_setting_to_json setting) ]))
                   ~error:(fun refused -> Error (problem refused))
                   (Agents.undo_setting agents ~by (Goal_id goal)))));
      tool "undo_arrangement" "Takes back what a goal changed in the person's arrangement of TeaIDE: the docks, views and layouts go back to how they were."
        Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              Lwt.map
                (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("goal", `String goal) ])) ~error:(fun refused -> Error (problem refused)))
                (Agents.unarrange agents (Goal_id goal))));
      tool "pin_session" "Pins a session, a goal or an Ask thread, to the top of the sessions list."
        Integration.Client.Changes [ goal_id; thread_id ] []
        (fun arguments -> marked arguments Pinned_session);
      tool "unpin_session" "Unpins a session." Integration.Client.Changes [ goal_id; thread_id ] [] (fun arguments -> marked arguments Unpinned_session);
      tool "stop_goal" "Stops a running goal and all of its agents." Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              Lwt.return
                (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("goal", `String goal) ])) ~error:(fun refused -> Error (problem refused))
                   (Agents.stop_goal agents (Goal_id goal)))));
      tool "continue" "Goes on with a goal its token budget stopped, under a larger budget for that goal alone: each agent the budget stopped resumes in its own worktree from its journal, and parts never begun start."
        Integration.Client.Changes
        [ goal_id; ("budget", Whole, "The goal's new token budget, above the tokens it spent.") ]
        [ "goal"; "budget" ]
        (fun arguments ->
          needed "goal" arguments (fun goal ->
              match number "budget" arguments with
              | None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "budget") ])
              | Some budget ->
                  Lwt.return
                    (Result.fold
                       ~ok:(fun () -> Ok (`Assoc [ ("goal", `String goal); ("budget", `Int budget) ]))
                       ~error:(fun refused -> Error (problem refused))
                       (Agents.continue_goal agents
                          ~by:(match owner with Person { name; _ } -> name | Assistant { model } -> model)
                          (Goal_id goal) ~budget))));
      tool "stop_agent" "Stops one running agent." Integration.Client.Changes [ ("agent", Text, "An agent id, such as a3.") ] [ "agent" ]
        (fun arguments ->
          needed "agent" arguments (fun agent ->
              Lwt.return
                (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("agent", `String agent) ])) ~error:(fun refused -> Error (problem refused))
                   (Agents.stop_agent agents (Agent_id agent)))));
      tool "schedules" "Every scheduled goal: its text, interval, runs so far, state, when it next starts and its last goal." Integration.Client.Reads
        [] [] (fun _ ->
          let events = Log.since log 0 in
          Lwt.return_ok (`Assoc [ ("schedules", `List (List.map (described events) (schedules events))) ]));
      tool "schedule_goal" "Starts the same goal again every given number of minutes, a new goal each time, until it has run the given times."
        Integration.Client.Changes
        [
          ("text", Text, "What the agents should do on each run.");
          ("every_minutes", Whole, "Minutes between runs, at least 1.");
          ("runs", Whole, "Stop after this many runs; forever when left out.");
        ]
        [ "text"; "every_minutes" ]
        (fun arguments ->
          needed "text" arguments (fun text ->
              match number "every_minutes" arguments with
              | Some every_minutes when every_minutes >= 1 ->
                  let id = Printf.sprintf "s%d" (Log.last log + 1) in
                  appended
                    (Schedule_created { schedule = Schedule_id id; text; every_minutes; runs = Option.map (max 1) (number "runs" arguments) })
                    (`Assoc [ ("schedule", `String id) ])
              | Some _ -> Lwt.return_error (failed "invalid_interval" [ ("every_minutes", Yojson.Safe.Util.member "every_minutes" arguments) ])
              | None -> Lwt.return_error (failed "missing_argument" [ ("argument", `String "every_minutes") ])));
      tool "pause_schedule" "Pauses a schedule; it starts no goal until resumed." Integration.Client.Changes [ schedule_id ] [ "schedule" ]
        (fun arguments ->
          schedule_named arguments (fun _ s ->
              appended (Schedule_paused { schedule = Schedule_id s.id }) (`Assoc [ ("schedule", `String s.id) ])));
      tool "resume_schedule" "Resumes a paused schedule." Integration.Client.Changes [ schedule_id ] [ "schedule" ] (fun arguments ->
          schedule_named arguments (fun _ s -> appended (Schedule_resumed { schedule = Schedule_id s.id }) (`Assoc [ ("schedule", `String s.id) ])));
      tool "delete_schedule" "Deletes a schedule; goals it started keep running." Integration.Client.Changes [ schedule_id ] [ "schedule" ] (fun arguments ->
          schedule_named arguments (fun _ s -> appended (Schedule_deleted { schedule = Schedule_id s.id }) (`Assoc [ ("schedule", `String s.id) ])));
      tool "run_schedule" "Starts a schedule's goal now, as one of its runs." Integration.Client.Changes [ schedule_id ] [ "schedule" ] (fun arguments ->
          schedule_named arguments (fun events s ->
              match standing events s with
              | Spent -> Lwt.return_error (failed "schedule_finished" [ ("schedule", `String s.id) ])
              | Held { goal; _ } -> Lwt.return_error (failed "schedule_running" [ ("schedule", `String s.id); ("goal", `String goal) ])
              | Due _ -> (
                  match fire s with
                  | Started { goal = Goal_id goal } -> Lwt.return_ok (`Assoc [ ("schedule", `String s.id); ("goal", `String goal) ])
                  | Refused { problem = refused } -> Lwt.return_error (problem refused))));
    ]
  in
  let rec tick () =
    let now = Unix.gettimeofday () and events = Log.since log 0 and last = Log.last log in
    let waits =
      List.filter_map
        (fun (s : schedule) ->
          match (s.phase, standing events s) with
          | Active, Due due when due <= now ->
              ignore (fire s);
              None
          | Active, Due due -> Some (due -. now)
          | Active, (Held _ | Spent) | Paused, _ -> None)
        (schedules events)
    in
    let* () =
      Lwt.pick
        (Lwt.map ignore (Log.after log last)
        :: Option.to_list (Option.map (fun wait -> Lwt_unix.sleep wait) (List.nth_opt (List.sort compare waits) 0)))
    in
    tick ()
  in
  Result.map
    (fun () -> Lwt.async tick)
    (Integration.Hub.host hub ~name:"agents" ~title:"Agents" ~category:"TeaIDE"
       ~changed:(fun () -> Lwt.pick [ Lwt.map ignore (Log.after log (Log.last log)); Converse.grown converse ])
       tools)
