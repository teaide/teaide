(** How far an agent got, as the log tells it. *)
type phase = Spawned | Working of { step : int; doing : string } | Finished | Broke of Fault.t | Halted

(** Whether an agent is heard from, as the watchdog journaled it: heard, or not responding while it waited on something. *)
type silence = Heard | Unheard of Protocol.agent_wait

(** How an agent's tokens were counted: all as the provider reported them, or some estimated from the text's length. *)
type tally = Reported | Partly_estimated

type agent = {
  id : string;
  title : string;
  task : string;
  goal : string;
  parent : string;  (** The agent that planned this one, or "" for a goal's planner. *)
  phase : phase;
  tokens : int;  (** What its turns cost its goal's budget: tokens read from the provider's cache at a tenth. *)
  tally : tally;
  since : float;  (** When it last started something: spawned, a step, a model turn, a resume. *)
  turns : int;  (** The model turns it took. *)
  reading : string list;  (** The files it read last. *)
  turn : int;  (** The turn of its goal's session it works in: 0 for the goal itself, then each follow-up. *)
  silence : silence;
  role : Protocol.agent_role option;  (** What it is for, when it has a role apart from its task: the widget maker. *)
}

(** Something an agent waits on the human for; a question carries its options. *)
type waiting = {
  key : string;
  agent : string;
  title : string;
  kind : [ `Question of string list | `Review | `Consent | `Conflict ];
}

(** Who a turn of a session came from: the person's words, or a hand-off the person asked for. *)
type voice = Person | Handoff

(** One turn of a session: its number, its words, who they came from and when. *)
type turn = { number : int; said : string; voice : voice; at : float }

(** A line of what the session did besides the person's words, after the turn it came in. *)
type note = { after : int; line : string; noted : float }

(** What a goal's runs took together: model turns, fresh input tokens, cached input tokens, output tokens, seconds. *)
type measure = { turns : int; input : int; cached : int; output : int; seconds : float }

(** A goal as the log tells it: its words, its token budget and branch once agents run it, and how it ended. *)
type goal = {
  id : string;
  text : string;
  budget : int;
  branch : string;
  ended : string;
  target : string;  (** "workspace" for the person's TeaIDE, "project" for its code, "" until it is known. *)
  turns : turn list;  (** The session's turns, oldest first: the goal's own words, then each follow-up. *)
  notes : note list;  (** Oldest first. *)
  made : string;  (** The widget its maker made last, or "". *)
  why : string;  (** In Markdown, why it could not start and how to fix that, or "". *)
  over : int;  (** The tokens its last turn went past the budget when that stopped it, else 0. *)
  touched : float;  (** When anything of it last happened. *)
  measured : measure option;  (** What its runs took, once one ended. *)
}

(** An Ask thread as the log tells it: its first question, how its newest one stands, and when. *)
type asking = { thread : string; title : string; standing : string; began : float; last : float }

(** What one agent did: its steps, how it ended, the rules it was given, the files it changed, and what the person
    answered it. *)
type trail = {
  agent : string;
  steps : string list;  (** Newest first. *)
  summary : string;
  rules : string list;
  changed : string list;
  answers : (string * string) list;  (** Newest first: the question and the choice. *)
  thoughts : (string * float) list;  (** Newest first: each model turn's thinking and how long the turn took. *)
}

(** What became of a staged diff. *)
type verdict = Pending | Accepted | Returned of string | Rejected | Merged | Conflicted

(** A diff staged for review: who wrote it, what it claims, its hunks and what became of it. *)
type staged = { diff : string; author : string; claim : string; hunks : Protocol.hunk list; verdict : verdict }

(** How a widget builds as the log tells it. *)
type built =
  | Live
  | Building
  | Waiting of string  (** For the integration with this title to connect. *)
  | Failed

(** A widget as the log tells it: whether it builds, whether its root is a screen, and where its file is. *)
type hosted = { name : string; built : built; shape : [ `Screen | `Card ]; place : Standing.place }

(** A question an agent asked, by decision, so its answer lands in the agent's trail. *)
type asked = { decision : string; asker : string; question : string }

type folded = {
  goals : goal list;
  authors : (string * string) list;  (** The agent of each staged diff. *)
  agents : agent list;
  waiting : waiting list;
  trails : trail list;
  asked : asked list;
  staged : staged list;
  hosted : hosted list;
  packed : string list;  (** Widgets that belong to a workspace pack. *)
  threads : asking list;
  asked_threads : (string * string) list;  (** The thread of each question. *)
  pinned : Protocol.session_ref list;
}

let fold events =
  let settle (folded : folded) (event : Protocol.event) =
    let agent (Protocol.Agent_id id) change =
      { folded with agents = List.map (fun (a : agent) -> if a.id = id then change a else a) folded.agents }
    in
    let traced id change trails =
      (if List.exists (fun (t : trail) -> t.agent = id) trails then trails
       else trails @ [ { agent = id; steps = []; summary = ""; rules = []; changed = []; answers = []; thoughts = [] } ])
      |> List.map (fun (t : trail) -> if t.agent = id then change t else t)
    in
    let settled key = { folded with waiting = List.filter (fun (w : waiting) -> w.key <> key) folded.waiting } in
    let judged key verdict = List.map (fun (d : staged) -> if d.diff = key then { d with verdict } else d) folded.staged in
    let hosting name change =
      (if List.exists (fun (h : hosted) -> h.name = name) folded.hosted then folded.hosted
       else folded.hosted @ [ { name; built = Building; shape = `Card; place = { config = None; path = None; source = None; dropped = [] } } ])
      |> List.map (fun (h : hosted) -> if h.name = name then change h else h)
    in
    let folded =
      let goal_of =
        match event.body with
        | Goal_created { goal; _ } | Goal_launched { goal; _ } | Goal_ended { goal; _ } | Goal_followed { goal; _ } | Goal_rewound { goal; _ }
        | Goal_budget_raised { goal; _ } | Widget_made { goal; _ } | Diff_merged { goal; _ } | Goal_arranged { goal; _ } ->
            Some goal
        | Agent_spawned { goal; _ } -> Some goal
        | Agent_step { agent = Agent_id key; _ } | Agent_finished { agent = Agent_id key; _ } | Budget_tick { agent = Agent_id key; _ } | Agent_thought { agent = Agent_id key; _ } | Decision_asked { agent = Agent_id key; _ } ->
            Option.map (fun (a : agent) -> Protocol.Goal_id a.goal) (List.find_opt (fun (a : agent) -> a.id = key) folded.agents)
        | _ -> None
      in
      Option.fold ~none:folded
        ~some:(fun (Protocol.Goal_id id) -> { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with touched = event.ts } else g) folded.goals })
        goal_of
    in
    let latest_turn id = Option.fold ~none:0 ~some:(fun (g : goal) -> List.fold_left (fun _ (turn : turn) -> turn.number) 0 g.turns) (List.find_opt (fun (g : goal) -> g.id = id) folded.goals) in
    match event.body with
    | Goal_created { goal = Goal_id id; text } ->
        { folded with goals = folded.goals @ [ { id; text; budget = 0; branch = ""; ended = ""; target = ""; turns = [ { number = 0; said = text; voice = Person; at = event.ts } ]; notes = []; made = ""; why = ""; over = 0; touched = event.ts; measured = None } ] }
    | Goal_followed { goal = Goal_id id; turn; text; target; _ } ->
        let voice = match target with Handed_off _ -> Handoff | To_goal | To_agent _ -> Person in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with ended = ""; why = ""; over = 0; turns = g.turns @ [ { number = turn; said = text; voice; at = event.ts } ] } else g) folded.goals }
    | Goal_rewound { goal = Goal_id id; turn } ->
        let dropped = List.filter_map (fun (a : agent) -> if a.goal = id && a.turn = turn then Some a.id else None) folded.agents in
        let gone key = List.mem key dropped in
        {
          folded with
          goals =
            List.map
              (fun (g : goal) -> if g.id = id then { g with turns = List.filter (fun (kept : turn) -> kept.number <> turn) g.turns } else g)
              folded.goals;
          agents = List.filter (fun (a : agent) -> not (gone a.id)) folded.agents;
          waiting = List.filter (fun (w : waiting) -> not (gone w.agent)) folded.waiting;
          trails = List.filter (fun (t : trail) -> not (gone t.agent)) folded.trails;
          staged = List.filter (fun (d : staged) -> not (gone d.author)) folded.staged;
        }
    | Widget_made { goal = Goal_id id; widget = Widget_id name; path; source; config; _ } ->
        {
          folded with
          goals = List.map (fun (g : goal) -> if g.id = id then { g with made = name } else g) folded.goals;
          hosted = hosting name (fun h -> { h with place = { config; path = Some path; source; dropped = [] } });
        }
    | Session_marked { session; pin = Pinned_session } -> { folded with pinned = session :: List.filter (fun known -> known <> session) folded.pinned }
    | Session_marked { session; pin = Unpinned_session } -> { folded with pinned = List.filter (fun known -> known <> session) folded.pinned }
    | Question_asked { question = Question_id key; text; conversation; _ } ->
        let thread = Option.fold ~none:key ~some:(fun (Protocol.Conversation_id id) -> id) conversation in
        {
          folded with
          threads =
            (match List.exists (fun (a : asking) -> a.thread = thread) folded.threads with
            | true -> List.map (fun (a : asking) -> if a.thread = thread then { a with standing = "running"; last = event.ts } else a) folded.threads
            | false -> folded.threads @ [ { thread; title = text; standing = "running"; began = event.ts; last = event.ts } ]);
          asked_threads = (key, thread) :: folded.asked_threads;
        }
    | Question_answered { question = Question_id key; _ } | Question_failed { question = Question_id key; _ } ->
        let standing = match event.body with Question_answered _ -> "done" | _ -> "failed" in
        Option.fold ~none:folded
          ~some:(fun thread -> { folded with threads = List.map (fun (a : asking) -> if a.thread = thread then { a with standing; last = event.ts } else a) folded.threads })
          (List.assoc_opt key folded.asked_threads)
    | Goal_routed { goal = Goal_id id; target; _ } ->
        let target = match target with Workspace _ -> "workspace" | Project -> "project" in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with target } else g) folded.goals }
    | Goal_launched { goal = Goal_id id; budget; branch; _ } ->
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with budget; branch } else g) folded.goals }
    | Goal_budget_raised { goal = Goal_id id; budget; _ } ->
        let line = Printf.sprintf "Budget raised to %s · continued" (match budget >= 1_000_000 with true -> Printf.sprintf "%gM" (float_of_int budget /. 1e6) | false -> Printf.sprintf "%dk" (budget / 1000)) in
        {
          folded with
          goals =
            List.map
              (fun (g : goal) -> if g.id = id then { g with budget; ended = ""; why = ""; over = 0; notes = g.notes @ [ { after = latest_turn id; line; noted = event.ts } ] } else g)
              folded.goals;
        }
    | Agent_resumed { agent = Agent_id key as id; _ } ->
        let steps = Option.fold ~none:[] ~some:(fun (t : trail) -> t.steps) (List.find_opt (fun (t : trail) -> t.agent = key) folded.trails) in
        agent id (fun a ->
            {
              a with
              since = event.ts;
              phase =
                Option.fold ~none:Spawned ~some:(fun doing -> Working { step = List.length steps; doing }) (List.nth_opt steps 0);
            })
    | Goal_measured { goal = Goal_id id; turns; input_tokens; cached_tokens; output_tokens; seconds; _ } ->
        let added (measure : measure) =
          { turns = measure.turns + turns; input = measure.input + input_tokens; cached = measure.cached + cached_tokens; output = measure.output + output_tokens; seconds = measure.seconds +. seconds }
        in
        let none = { turns = 0; input = 0; cached = 0; output = 0; seconds = 0. } in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with measured = Some (added (Option.value ~default:none g.measured)) } else g) folded.goals }
    | Goal_ended { goal = Goal_id id; ending } ->
        let ended =
          match ending with
          | Completed _ -> "done"
          | Stopped -> "stopped"
          | Over_budget _ -> "over-budget"
          | No_work _ -> "no-work"
          | Plan_failed | Plan_empty | Isolation_failed _ | Plan_unreadable _ -> "failed"
          | Toolchain_missing _ -> "no-toolchain"
        in
        let why = match ending with Toolchain_missing { switch; missing } -> Toolchain.remedy ~switch missing | _ -> "" in
        let over = match ending with Over_budget { over; _ } -> Option.value ~default:0 over | _ -> 0 in
        let ours (w : waiting) = List.exists (fun (a : agent) -> a.id = w.agent && a.goal = id) folded.agents in
        {
          folded with
          goals = List.map (fun (g : goal) -> if g.id = id then { g with ended; why; over } else g) folded.goals;
          waiting = List.filter (fun w -> not (ours w)) folded.waiting;
        }
    | Agent_spawned { agent = Agent_id id; goal = Goal_id goal; task; parent; title; role } ->
        let parent = Option.fold ~none:"" ~some:(fun (Protocol.Agent_id parent) -> parent) parent in
        let title = Option.value ~default:(Plan.Task.title_of task) title in
        {
          folded with
          agents = folded.agents @ [ { id; title; task; goal; parent; phase = Spawned; tokens = 0; tally = Reported; since = event.ts; turns = 0; reading = []; turn = latest_turn goal; silence = Heard; role } ];
        }
    | Agent_step { agent = Agent_id key as id; step; description } ->
        let working = agent id (fun a -> { a with phase = Working { step; doing = description }; since = event.ts; reading = []; silence = Heard }) in
        { working with trails = traced key (fun t -> { t with steps = description :: t.steps }) working.trails }
    | Agent_finished { agent = Agent_id key as id; summary } ->
        let finished = agent id (fun a -> { a with phase = Finished }) in
        { finished with trails = traced key (fun t -> { t with summary }) finished.trails }
    | Agent_failed { agent = id; reason } -> agent id (fun a -> { a with phase = Broke (Fault.of_reason reason) })
    | Agent_faulted { agent = id; fault } -> agent id (fun a -> { a with phase = Broke (Fault.of_fault fault) })
    | Agent_stopped { agent = Agent_id key as id; _ } ->
        let halted = agent id (fun a -> { a with phase = Halted }) in
        { halted with waiting = List.filter (fun (w : waiting) -> w.agent <> key) halted.waiting }
    | Agent_touched { agent = Agent_id key as id; changed; read } ->
        let folded = match read with [] -> agent id (fun a -> { a with silence = Heard }) | _ :: _ -> agent id (fun a -> { a with reading = read; silence = Heard }) in
        { folded with trails = traced key (fun t -> { t with changed = List.sort_uniq compare (t.changed @ changed) }) folded.trails }
    | Agent_ruled { agent = Agent_id key; rules } ->
        { folded with trails = traced key (fun t -> { t with rules = List.map (fun (rule : Protocol.rule_applied) -> rule.path) rules }) folded.trails }
    | Diff_merged { diff = Diff_id key; _ } -> { folded with staged = judged key Merged }
    | Consent_asked { consent = Consent_id key; asker = For_agent (Agent_id agent); call; _ } ->
        let title =
          match call with
          | Integration_call { integration; tool; _ } -> integration ^ "." ^ tool
          | Command_call { title; _ } -> "run " ^ title
          | Teagent_question { question } -> question
          | App_rights { title; _ } -> "rights for " ^ title
          | Toolchain_switch { switch; _ } -> "use opam switch " ^ switch
          | App_install { title; step = Fresh_install; _ } -> "install " ^ title
          | App_install { title; step = Grown_rights _; _ } -> "update " ^ title
        in
        { folded with waiting = folded.waiting @ [ { key; agent; title; kind = `Consent } ] }
    | Consent_asked { asker = For_widget _ | For_review _ | For_teaide; _ } -> folded
    | Consent_answered { consent = Consent_id key; _ } -> settled key
    | Merge_conflicted { diff = Diff_id key; files; _ } ->
        let agent = Option.value ~default:"" (List.assoc_opt key folded.authors) in
        {
          folded with
          waiting = List.filter (fun (w : waiting) -> w.key <> key) folded.waiting @ [ { key; agent; title = String.concat ", " files; kind = `Conflict } ];
          staged = judged key Conflicted;
        }
    | Merge_resolved { diff = Diff_id key; _ } -> settled key
    | Budget_tick { agent = id; input_tokens; output_tokens; counted; cached_tokens; _ } ->
        let tally (a : agent) = match counted with Some Tokens_estimated -> Partly_estimated | Some Tokens_reported | None -> a.tally in
        let cached = Option.value ~default:0 cached_tokens in
        let charged = Servers.Meter.charged ~fresh:(input_tokens - cached) ~cached ~output:output_tokens in
        agent id (fun a -> { a with tokens = a.tokens + charged; tally = tally a; turns = a.turns + 1; since = event.ts; silence = Heard })
    | Agent_thought { agent = Agent_id key; thinking; seconds } -> { folded with trails = traced key (fun t -> { t with thoughts = (thinking, seconds) :: t.thoughts }) folded.trails }
    | Agent_unresponsive { agent = id; waiting; _ } -> agent id (fun a -> { a with silence = Unheard waiting })
    | Agent_responding { agent = id } -> agent id (fun a -> { a with silence = Heard })
    | Agent_retried { agent = id; _ } -> agent id (fun a -> { a with silence = Heard; since = event.ts })
    | Diff_staged { diff = Diff_id key; author; claim; hunks; _ } ->
        let agent = match author with By_agent (Agent_id id) -> id | By_person | By_widget _ -> "" in
        {
          folded with
          waiting = folded.waiting @ [ { key; agent; title = claim; kind = `Review } ];
          authors = (key, agent) :: folded.authors;
          staged = folded.staged @ [ { diff = key; author = agent; claim; hunks; verdict = Pending } ];
        }
    | Diff_applied { diff = Diff_id key; _ } -> settled key
    | Diff_accepted { diff = Diff_id key } -> { (settled key) with staged = judged key Accepted }
    | Diff_returned { diff = Diff_id key; note } -> { (settled key) with staged = judged key (Returned note) }
    | Diff_rejected { diff = Diff_id key } -> { (settled key) with staged = judged key Rejected }
    | Decision_asked { decision = Decision_id key; agent = Agent_id agent; question; options; _ } ->
        {
          folded with
          waiting = folded.waiting @ [ { key; agent; title = question; kind = `Question options } ];
          asked = { decision = key; asker = agent; question } :: folded.asked;
        }
    | Decision_answered { decision = Decision_id key; choice } ->
        let answered = settled key in
        Option.fold ~none:answered
          ~some:(fun (asked : asked) ->
            { answered with trails = traced asked.asker (fun t -> { t with answers = (asked.question, choice) :: t.answers }) answered.trails })
          (List.find_opt (fun (asked : asked) -> asked.decision = key) folded.asked)
    | Widget_installed { widget = Widget_id name; path; config; _ } ->
        {
          folded with
          hosted =
            hosting name (fun h ->
                {
                  h with
                  built = (match h.built with Live -> Live | Building | Waiting _ | Failed -> Building);
                  place =
                    Option.fold ~none:h.place
                      ~some:(fun at -> { h.place with config; path = Some at; source = (match h.place.path with Some known when known = at -> h.place.source | Some _ | None -> None) })
                      path;
                });
        }
    | Widget_failed { widget = Widget_id name; failure = Integration_off { integration; _ } | Integration_failed { integration; _ } } ->
        { folded with hosted = hosting name (fun h -> { h with built = Waiting integration }) }
    | Widget_failed { widget = Widget_id name; _ } -> { folded with hosted = hosting name (fun h -> { h with built = Failed }) }
    | Widget_waiting { widget = Widget_id name; integration } -> { folded with hosted = hosting name (fun h -> { h with built = Waiting integration }) }
    | Widget_dropped { widget = Widget_id name; config = None } -> { folded with hosted = List.filter (fun (h : hosted) -> h.name <> name) folded.hosted }
    | Widget_dropped { widget = Widget_id name; config = Some config } ->
        { folded with hosted = hosting name (fun h -> { h with place = { h.place with dropped = config :: List.filter (( <> ) config) h.place.dropped } }) }
    | Widget_live { widget = Widget_id name; shape; _ } ->
        {
          folded with
          hosted = hosting name (fun h -> { h with built = Live; shape = (match shape with Screen_shape _ -> `Screen | Card_shape -> `Card) });
        }
    | Pack_installed { widget = Widget_id name; _ } -> { folded with packed = name :: folded.packed }
    | Person_invited _ | Comment_added _ | Thread_resolved _ | Schedule_created _ | Schedule_paused _
    | Schedule_resumed _ | Schedule_deleted _ | Schedule_fired _ | Goal_contexted _ | Agent_message _ | Question_step _ | Question_touched _ | Question_message _
    | Session_set _ | Session_undone _ | Goal_arranged _ | Goal_unarranged _ | Viewer_set _ | Layout_committed _ | Arrangement_committed _ | Device_paired _ | Device_revoked _
    | Push_subscribed _ | Push_unsubscribed _ | Workspace_built _ | Workspace_failed _ | Workspace_fell_back _ | Layer_proposed _ | Layer_accepted _
    | Layer_declined _ | Member_joined _ | Access_requested _ | Access_asked _ | Access_granted _ | Access_denied _ | Work_imported _ | Pull_landed _ | Pull_ruled _ | Pull_ended _
    | Review_ruled _ | Review_stood _ | Goal_asked _ | Invite_issued _ | Invite_revoked _ | Member_signed_in _ | Member_departed _ | Github_connected _
    | Design_shot _ | Design_critiqued _ | Log_repaired _ | Log_set_aside _ | Wheel_taken _ | Wheel_handed _ | Wheel_interjected _ | Wheel_let_in _ | Wheel_reached _ | Workspace_suggested _ | Chat_queued _ | Chat_queue_started _ | Chat_queue_finished _ | Chat_placed _ | Chat_moved _ | Worktree_retired _ | Run_asked _ | Run_answered _ | Capability_asked _ | Capability_answered _ | Integration_called _ | Widget_kept _ | Mount_online _ | Mount_offline _ | Machine_connected _ | Machine_disconnected _ | Agent_ran _ | Agent_noted _ | App_installed _ | App_updated _ | App_removed _ | Widget_aimed _ | Agent_acted _ | Question_acted _ | Diff_file_ruled _ | Chat_appeared _ | Chat_vanished _ | Chat_access_granted _ | Chat_access_removed _ | Bar_placed _ | Chat_opener_set _ | Chat_handed _ | Chat_edits_chosen _ | Room_opened _ | Room_joined _ | Room_roles _ | Room_narrowed _ | Room_task_written _ | Room_task_titled _ | Room_claimed _ | Room_said _ | Room_turn_began _ | Room_stepped _ | Room_acted _ | Room_edited _ | Room_spoke _ | Room_turn_ended _ | Room_caught_up _ | Room_checkpoint _ | Room_agents_set _ | Room_agent_paused _ | Room_agent_left _ | Room_owner_asked _ | Room_owner_answered _ | Room_spent _ | Browser_pinned _ | Browser_pin_resolved _ | Browser_driven _ ->
        folded
  in
  List.fold_left settle
    { goals = []; authors = []; agents = []; waiting = []; trails = []; asked = []; staged = []; hosted = []; packed = []; threads = []; pinned = []; asked_threads = [] }
    events

let sources ~standing events =
  let folded = fold events in
  let waits id = List.exists (fun (w : waiting) -> w.agent = id) folded.waiting in
  let state (a : agent) =
    match (a.phase, a.silence) with
    | _ when waits a.id -> "needs-you"
    | (Spawned | Working _), Unheard _ -> "unresponsive"
    | Spawned, Heard -> "queued"
    | Working _, Heard -> "running"
    | Finished, _ -> "done"
    | Broke _, _ -> "failed"
    | Halted, _ -> "stopped"
  in
  let strings items = `List (List.map (fun item -> `String item) items) in
  let agents =
    List.map
      (fun (a : agent) ->
        let step, doing = match a.phase with Working { step; doing } -> (step, doing) | _ -> (0, "") in
        `Assoc
          [
            ("id", `String a.id);
            ("title", `String a.title);
            ("role", Option.fold ~none:`Null ~some:(fun (role : Protocol.agent_role) -> match role with Widget_maker -> `String "Widget maker") a.role);
            ("task", `String a.task);
            ("goal", `String a.goal);
            ("parent", `String a.parent);
            ("state", `String (state a));
            ("step", `Int step);
            ("doing", `String doing);
            ("tokens", `Int a.tokens);
            ("counted", `String (match a.tally with Reported -> "reported" | Partly_estimated -> "estimated"));
            ("since", `Float a.since);
            ("turns", `Int a.turns);
            ("reading", strings a.reading);
            ("turn", `Int a.turn);
            ("fault", match a.phase with Broke fault -> `Assoc [ ("said", `String fault.said); ("next", `String (Fault.next_name fault.next)) ] | Spawned | Working _ | Finished | Halted -> `Null);
            ( "quiet",
              `String
                (match (a.phase, a.silence) with
                | (Finished | Broke _ | Halted), _ | _, Heard -> ""
                | (Spawned | Working _), Unheard Awaiting_model -> "It asked the model and no reply came."
                | (Spawned | Working _), Unheard (Awaiting_tool { tool }) -> "It called " ^ tool ^ " and no answer came."
                | (Spawned | Working _), Unheard Own_work -> "No model call or tool of it is open, and it did nothing." ) );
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
                     | `Question _ -> "question"
                     | `Review -> "review"
                     | `Consent -> "consent"
                     | `Conflict -> "conflict") );
                 ("options", strings (match w.kind with `Question options -> options | `Review | `Consent | `Conflict -> []));
               ])
           folded.waiting) );
    ( "goals",
      `List
        (List.map
           (fun ({ id = goal; text; budget; branch; ended; target; turns; notes; made; why; over; measured; _ } : goal) ->
             `Assoc
               [
                 ("id", `String goal);
                 ("text", `String text);
                 ( "turns",
                   `List
                     (List.map
                        (fun (turn : turn) ->
                          `Assoc
                            [
                              ("number", `Int turn.number);
                              ("text", `String turn.said);
                              ("voice", `String (match turn.voice with Person -> "person" | Handoff -> "handoff"));
                              ("at", `Float turn.at);
                            ])
                        turns) );
                 ("notes", `List (List.map (fun (note : note) -> `Assoc [ ("after", `Int note.after); ("text", `String note.line); ("at", `Float note.noted) ]) notes));
                 ("made", `String made);
                 ("why", `String why);
                 ("over", `Int over);
                 ( "measured",
                   Option.fold ~none:`Null
                     ~some:(fun (measure : measure) ->
                       `Assoc
                         [
                           ("turns", `Int measure.turns);
                           ("input", `Int measure.input);
                           ("cached", `Int measure.cached);
                           ("output", `Int measure.output);
                           ("seconds", `Float measure.seconds);
                         ])
                     measured );
                 ("budget", `Int budget);
                 ("branch", `String branch);
                 ("ended", `String ended);
                 ("target", `String target);
                 ("agents", `Int (count goal (fun _ -> true)));
                 ("done", `Int (count goal (fun a -> a.phase = Finished)));
                 ("failed", `Int (count goal (fun a -> match a.phase with Broke _ -> true | Spawned | Working _ | Finished | Halted -> false)));
                 ( "tokens",
                   `Int
                     (List.fold_left (fun sum a -> if a.goal = goal then sum + a.tokens else sum) 0 folded.agents) );
               ])
           folded.goals) );
    ( "branches",
      let labelled ~branch ~goal ~title ~agent ~agent_title =
        `Assoc
          [
            ("branch", `String branch);
            ("worktree", `String (match String.split_on_char '/' branch with "teaide" :: (_ :: _ as name) -> ".teaide/worktrees/" ^ String.concat "/" name | _ -> ""));
            ("goal", `String goal);
            ("title", `String title);
            ("agent", `String agent);
            ("agentTitle", `String agent_title);
          ]
      in
      `List
        (List.concat_map
           (fun (g : goal) ->
             match g.branch with
             | "" -> []
             | branch ->
                 labelled ~branch ~goal:g.id ~title:g.text ~agent:"" ~agent_title:""
                 :: List.map
                      (fun (a : agent) -> labelled ~branch:(branch ^ "-" ^ a.id) ~goal:g.id ~title:g.text ~agent:a.id ~agent_title:a.title)
                      (List.filter (fun (a : agent) -> a.goal = g.id && a.parent <> "") folded.agents))
           folded.goals) );
    ( "budget",
      `Assoc
        [
          ("tokens", `Int (List.fold_left (fun sum a -> sum + a.tokens) 0 folded.agents));
          ("running", `Int (List.length (List.filter (fun a -> state a = "running") folded.agents)));
          ("waiting", `Int (List.length folded.waiting));
        ] );
    ( "staged",
      `List
        (List.map
           (fun (d : staged) ->
             let files =
               List.fold_left
                 (fun files (hunk : Protocol.hunk) ->
                   let { Staging.added; removed } = Staging.counted hunk in
                   match List.assoc_opt hunk.file files with
                   | Some (more, fewer) -> List.map (fun (file, counts) -> if file = hunk.file then (file, (more + added, fewer + removed)) else (file, counts)) files
                   | None -> files @ [ (hunk.file, (added, removed)) ])
                 [] d.hunks
             in
             `Assoc
               [
                 ("id", `String d.diff);
                 ("agent", `String d.author);
                 ("claim", `String d.claim);
                 ( "files",
                   `List
                     (List.map
                        (fun (path, (added, removed)) -> `Assoc [ ("path", `String path); ("added", `Int added); ("removed", `Int removed) ])
                        files) );
                 ( "verdict",
                   `String
                     (match d.verdict with
                     | Pending -> "pending"
                     | Accepted -> "accepted"
                     | Returned _ -> "returned"
                     | Rejected -> "rejected"
                     | Merged -> "merged"
                     | Conflicted -> "conflicted") );
                 ("note", `String (match d.verdict with Returned note -> note | Pending | Accepted | Rejected | Merged | Conflicted -> ""));
               ])
           folded.staged) );
    ( "widgets",
      `List
        (List.filter_map
           (fun (h : hosted) ->
             if List.mem h.name folded.packed then None
             else
               let recovery : Standing.recovery -> Yojson.Safe.t = function Recoverable -> `String "recoverable" | Unrecoverable -> `String "unrecoverable" in
               let built, more =
                 match ((standing h : Standing.t), h.built) with
                 | Dropped, _ -> ("dropped", [])
                 | Gone gone, _ -> ("gone", [ ("path", `String gone.path); ("recovery", recovery gone.recovery) ])
                 | Elsewhere elsewhere, _ -> ("elsewhere", [ ("path", `String elsewhere.path); ("recovery", recovery elsewhere.recovery) ])
                 | Here, Live -> ("live", [])
                 | Here, Building -> ("building", [])
                 | Here, Waiting integration -> ("waiting", [ ("integration", `String integration) ])
                 | Here, Failed -> ("failed", [])
               in
               Some
                 (`Assoc
                   ([ ("name", `String h.name); ("built", `String built); ("shape", `String (match h.shape with `Screen -> "screen" | `Card -> "card")) ] @ more)))
           folded.hosted) );
    ( "trails",
      `List
        (List.map
           (fun (t : trail) ->
             `Assoc
               [
                 ("agent", `String t.agent);
                 ("steps", strings (List.rev t.steps));
                 ("summary", `String t.summary);
                 ("rules", strings t.rules);
                 ("changed", strings t.changed);
                 ( "answers",
                   `List
                     (List.rev_map (fun (question, choice) -> `Assoc [ ("question", `String question); ("choice", `String choice) ]) t.answers) );
                 ("thoughts", `List (List.rev_map (fun (thinking, seconds) -> `Assoc [ ("thinking", `String thinking); ("seconds", `Float seconds) ]) t.thoughts));
               ])
           folded.trails) );
    ("evidence", `List (List.map Evidence.to_json (Evidence.of_events events)));
    ( "wheel",
      `List
        (List.map
           (fun (g : goal) ->
             let wheel = Sessions.Wheel.of_events (Goal_id g.id) events in
             `Assoc
               [
                 ("goal", `String g.id);
                 ("holder", Option.fold ~none:`Null ~some:(fun holder -> (Protocol.steerer_to_json holder :> Yojson.Safe.t)) (Sessions.Wheel.holder wheel));
                 ( "interjections",
                   `List
                     (List.map
                        (fun (said : Sessions.Wheel.interjection) ->
                          let (Protocol.Interjection_id id) = said.id in
                          `Assoc
                            [
                              ("interjection", `String id);
                              ("by", (Protocol.steerer_to_json said.by :> Yojson.Safe.t));
                              ("text", `String said.text);
                              ("at", `Float said.at);
                              ("comment", match said.source with Spoken -> `Null | From_comment { comment = Comment_id comment } -> `String comment);
                              ("agent", Option.fold ~none:`Null ~some:(fun (Protocol.Agent_id agent) -> `String agent) said.agent);
                              ( "standing",
                                `String (match said.standing with Waiting -> "waiting" | Let_in _ -> "let-in" | Reached _ -> "reached") );
                              ("reached", match said.standing with Reached (Agent_id agent) -> `String agent | Waiting | Let_in _ -> `Null);
                            ])
                        (Sessions.Wheel.said wheel)) );
               ])
           folded.goals) );
    ("pulls", `List (List.map (fun item -> (Inbox.Queue.Row.to_json (Inbox.Queue.row item) :> Yojson.Safe.t)) (Inbox.Queue.items (Inbox.Queue.of_events events))));
    ( "sessions",
      let pinned session = List.mem session folded.pinned in
      let goal_row (g : goal) =
        let mine = List.filter (fun (a : agent) -> a.goal = g.id) folded.agents in
        let standing =
          match (g.ended, List.exists (fun (a : agent) -> waits a.id) mine) with
          | "", true -> "needs-you"
          | "", false -> "running"
          | ("done" | "no-work"), _ -> "done"
          | "failed", _ -> "failed"
          | _, _ -> "stopped"
        in
        ( (pinned (Protocol.Goal_session { goal = Goal_id g.id }), g.touched),
          `Assoc
            [
              ("kind", `String "goal");
              ("id", `String g.id);
              ("title", `String g.text);
              ("standing", `String standing);
              ("ended", `String g.ended);
              ("target", `String g.target);
              ("turns", `Int (List.length g.turns));
              ("pinned", `Bool (pinned (Protocol.Goal_session { goal = Goal_id g.id })));
              ("since", `Float g.touched);
            ] )
      in
      let thread_row (a : asking) =
        ( (pinned (Protocol.Thread_session { conversation = Conversation_id a.thread }), a.last),
          `Assoc
            [
              ("kind", `String "thread");
              ("id", `String a.thread);
              ("title", `String a.title);
              ("standing", `String a.standing);
              ("ended", `String "");
              ("target", `String "");
              ("turns", `Int 0);
              ("pinned", `Bool (pinned (Protocol.Thread_session { conversation = Conversation_id a.thread })));
              ("since", `Float a.last);
            ] )
      in
      `List
        (List.map snd
           (List.stable_sort
              (fun ((first_pinned, first_since), _) ((second_pinned, second_since), _) ->
                match (first_pinned, second_pinned) with
                | true, false -> -1
                | false, true -> 1
                | true, true | false, false -> Float.compare second_since first_since)
              (List.map goal_row folded.goals @ List.map thread_row folded.threads))) );
    ]
