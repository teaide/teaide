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

let host log ~session agents hub =
  let rows key = Option.value ~default:`Null (List.assoc_opt key (Widgets.Rows.sources (Log.since log 0))) in
  let text key arguments = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let number key arguments =
    match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None
  in
  let needed key arguments found =
    Option.fold ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String key) ])) ~some:found (text key arguments)
  in
  let fire (s : schedule) =
    let firing : Protocol.firing =
      Result.fold ~ok:(fun goal -> Protocol.Started { goal }) ~error:(fun problem -> Protocol.Refused { problem }) (Agents.start agents s.text)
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
        ("properties", `Assoc (List.map (fun (key, kind, about) -> (key, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let tool name about access properties required serve : Integration.Hub.served =
    { tool = { name; about; access; schema = object_of properties required }; serve }
  in
  let goal_id = ("goal", "string", "A goal id, such as g12.") in
  let schedule_id = ("schedule", "string", "A schedule id, such as s40.") in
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
        [ ("goal", "string", "Only the agents of this goal.") ] [] (fun arguments ->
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
        [ ("id", "string", "An agent id (a3) or a goal id (g1).") ] [ "id" ] timeline;
      tool "usage" "Tokens spent: in total and per goal, against each goal's budget, with the model that ran it." Integration.Client.Reads [] [] usage;
      tool "wait" "Waits until a goal ends or something of it waits for the person, at most the given seconds." Integration.Client.Reads
        [ goal_id; ("seconds", "integer", "How long to wait, 1 to 600; 60 by default.") ] [ "goal" ] wait;
      tool "start_goal" "Starts a goal: a planner splits it into parts and an agent per part works in its own worktree." Integration.Client.Changes
        [ ("text", "string", "What the agents should do.") ] [ "text" ] (fun arguments ->
          needed "text" arguments (fun text ->
              Lwt.return
                (Result.fold
                   ~ok:(fun (Protocol.Goal_id goal) -> Ok (`Assoc [ ("goal", `String goal) ]))
                   ~error:(fun refused -> Error (problem refused))
                   (Agents.start agents text))));
      tool "stop_goal" "Stops a running goal and all of its agents." Integration.Client.Changes [ goal_id ] [ "goal" ] (fun arguments ->
          needed "goal" arguments (fun goal ->
              Lwt.return
                (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("goal", `String goal) ])) ~error:(fun refused -> Error (problem refused))
                   (Agents.stop_goal agents (Goal_id goal)))));
      tool "stop_agent" "Stops one running agent." Integration.Client.Changes [ ("agent", "string", "An agent id, such as a3.") ] [ "agent" ]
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
          ("text", "string", "What the agents should do on each run.");
          ("every_minutes", "integer", "Minutes between runs, at least 1.");
          ("runs", "integer", "Stop after this many runs; forever when left out.");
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
       ~changed:(fun () -> Lwt.map ignore (Log.after log (Log.last log)))
       tools)
