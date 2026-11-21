(** How far an agent got, as the log tells it. *)
type phase = Spawned | Working of { step : int; doing : string } | Finished | Broke | Halted

type agent = {
  id : string;
  task : string;
  goal : string;
  phase : phase;
  tokens : int;
}

(** Something an agent waits on the human for. *)
type waiting = { key : string; agent : string; title : string; kind : [ `Question | `Review | `Consent | `Conflict ] }

(** A goal as the log tells it: its words, its token budget once agents run it, and how it ended. *)
type goal = { id : string; text : string; budget : int; ended : string }

type folded = {
  goals : goal list;
  authors : (string * string) list;  (** The agent of each staged diff. *)
  agents : agent list;
  waiting : waiting list;
}

let fold events =
  let settle (folded : folded) (event : Protocol.event) =
    let agent (Protocol.Agent_id id) change =
      { folded with agents = List.map (fun (a : agent) -> if a.id = id then change a else a) folded.agents }
    in
    let settled key = { folded with waiting = List.filter (fun (w : waiting) -> w.key <> key) folded.waiting } in
    match event.body with
    | Goal_created { goal = Goal_id id; text } -> { folded with goals = folded.goals @ [ { id; text; budget = 0; ended = "" } ] }
    | Goal_launched { goal = Goal_id id; budget; _ } ->
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with budget } else g) folded.goals }
    | Goal_ended { goal = Goal_id id; ending } ->
        let ended =
          match ending with
          | Completed _ -> "done"
          | Stopped -> "stopped"
          | Over_budget _ -> "over-budget"
          | Plan_failed | Plan_empty | Isolation_failed _ -> "failed"
        in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with ended } else g) folded.goals }
    | Agent_spawned { agent = Agent_id id; goal = Goal_id goal; task; _ } ->
        { folded with agents = folded.agents @ [ { id; task; goal; phase = Spawned; tokens = 0 } ] }
    | Agent_step { agent = id; step; description } -> agent id (fun a -> { a with phase = Working { step; doing = description } })
    | Agent_finished { agent = id; _ } -> agent id (fun a -> { a with phase = Finished })
    | Agent_failed { agent = id; _ } | Agent_faulted { agent = id; _ } -> agent id (fun a -> { a with phase = Broke })
    | Agent_stopped { agent = Agent_id key as id; _ } ->
        let halted = agent id (fun a -> { a with phase = Halted }) in
        { halted with waiting = List.filter (fun (w : waiting) -> w.agent <> key) halted.waiting }
    | Agent_touched _ | Diff_merged _ -> folded
    | Consent_asked { consent = Consent_id key; asker = For_agent (Agent_id agent); call } ->
        let title =
          match call with
          | Integration_call { integration; tool; _ } -> integration ^ "." ^ tool
          | Teagent_question { question } -> question
        in
        { folded with waiting = folded.waiting @ [ { key; agent; title; kind = `Consent } ] }
    | Consent_asked { asker = For_widget _; _ } -> folded
    | Consent_answered { consent = Consent_id key; _ } -> settled key
    | Merge_conflicted { diff = Diff_id key; files; _ } ->
        let agent = Option.value ~default:"" (List.assoc_opt key folded.authors) in
        { folded with waiting = folded.waiting @ [ { key; agent; title = String.concat ", " files; kind = `Conflict } ] }
    | Merge_resolved { diff = Diff_id key; _ } -> settled key
    | Budget_tick { agent = id; input_tokens; output_tokens } ->
        agent id (fun a -> { a with tokens = a.tokens + input_tokens + output_tokens })
    | Diff_staged { diff = Diff_id key; author; claim; _ } ->
        let agent = match author with By_agent (Agent_id id) -> id | By_person -> "" in
        { folded with waiting = folded.waiting @ [ { key; agent; title = claim; kind = `Review } ]; authors = (key, agent) :: folded.authors }
    | Diff_accepted { diff = Diff_id key } | Diff_returned { diff = Diff_id key; _ } -> settled key
    | Decision_asked { decision = Decision_id key; agent = Agent_id agent; question; _ } ->
        { folded with waiting = folded.waiting @ [ { key; agent; title = question; kind = `Question } ] }
    | Decision_answered { decision = Decision_id key; _ } -> settled key
    | Widget_installed _ | Widget_failed _ | Widget_tree _ | Widget_patch _ | Person_invited _ | Comment_added _
    | Thread_resolved _ | Schedule_created _ | Schedule_paused _ | Schedule_resumed _ | Schedule_deleted _ | Schedule_fired _
    | Goal_contexted _ | Agent_ruled _ | Question_asked _ | Question_step _ | Question_answered _ | Question_failed _ | Viewer_set _
    | Device_paired _ | Device_revoked _ | Push_subscribed _ | Push_unsubscribed _ ->
        folded
  in
  List.fold_left settle { goals = []; authors = []; agents = []; waiting = [] } events

let sources events =
  let folded = fold events in
  let waits id = List.exists (fun (w : waiting) -> w.agent = id) folded.waiting in
  let state (a : agent) =
    match a.phase with
    | _ when waits a.id -> "needs-you"
    | Spawned -> "queued"
    | Working _ -> "running"
    | Finished -> "done"
    | Broke -> "failed"
    | Halted -> "stopped"
  in
  let agents =
    List.map
      (fun (a : agent) ->
        let step, doing = match a.phase with Working { step; doing } -> (step, doing) | _ -> (0, "") in
        `Assoc
          [
            ("id", `String a.id);
            ("task", `String a.task);
            ("goal", `String a.goal);
            ("state", `String (state a));
            ("step", `Int step);
            ("doing", `String doing);
            ("tokens", `Int a.tokens);
          ])
      folded.agents
  in
  let count goal wanted = List.length (List.filter (fun a -> a.goal = goal && wanted a) folded.agents) in
  [
    ("agents", `List agents);
    ( "decisions",
      `List
        (List.map
           (fun (w : waiting) ->
             `Assoc
               [
                 ("id", `String w.key);
                 ("agent", `String w.agent);
                 ("title", `String w.title);
                 ( "waiting",
                   `String
                     (match w.kind with
                     | `Question -> "question"
                     | `Review -> "review"
                     | `Consent -> "consent"
                     | `Conflict -> "conflict") );
               ])
           folded.waiting) );
    ( "goals",
      `List
        (List.map
           (fun ({ id = goal; text; budget; ended } : goal) ->
             `Assoc
               [
                 ("id", `String goal);
                 ("text", `String text);
                 ("budget", `Int budget);
                 ("ended", `String ended);
                 ("agents", `Int (count goal (fun _ -> true)));
                 ("done", `Int (count goal (fun a -> a.phase = Finished)));
                 ("failed", `Int (count goal (fun a -> a.phase = Broke)));
                 ( "tokens",
                   `Int
                     (List.fold_left (fun sum a -> if a.goal = goal then sum + a.tokens else sum) 0 folded.agents) );
               ])
           folded.goals) );
    ( "budget",
      `Assoc
        [
          ("tokens", `Int (List.fold_left (fun sum a -> sum + a.tokens) 0 folded.agents));
          ("running", `Int (List.length (List.filter (fun a -> state a = "running") folded.agents)));
          ("waiting", `Int (List.length folded.waiting));
        ] );
  ]
