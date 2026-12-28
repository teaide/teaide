(** How far an agent got, as the log tells it. *)
type phase = Spawned | Working of { step : int; doing : string } | Finished | Broke of Fault.t | Halted

(** Whether an agent is heard from, as the watchdog journaled it: heard, or not responding while it waited on something. *)
type silence = Heard | Unheard of Protocol.agent_wait

(** How an agent's tokens were counted: all as the provider reported them, or some estimated from the text's length. *)
type tally = Reported [@name "reported"] | Partly_estimated [@name "estimated"] [@@deriving to_json] [@@compact_variants]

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
type voice = Person [@name "person"] | Handoff [@name "handoff"] [@@deriving to_json] [@@compact_variants]

(** One turn of a session: its number, its words, who they came from and when. *)
type turn = { number : int; said : string; voice : voice; at : float }

(** A line of what the session did besides the person's words, after the turn it came in. *)
type note = { after : int; line : string; noted : float }

(** What a goal's runs took together: model turns, fresh input tokens, cached input tokens, output tokens, seconds. *)
type measure = { turns : int; input : int; cached : int; output : int; seconds : float }

(** How a goal ended; one going on is written as the empty word. *)
module Ending = struct
  type t =
    | Not_ended [@name ""]
    | Done [@name "done"]
    | Stopped [@name "stopped"]
    | Over_budget [@name "over-budget"]
    | No_work [@name "no-work"]
    | Failed [@name "failed"]
    | No_toolchain [@name "no-toolchain"]
  [@@deriving to_json] [@@compact_variants]
end

(** What a goal changes: the person's TeaIDE or its project's code; written as the empty word until it is known. *)
module Target = struct
  type t = Unknown [@name ""] | Workspace [@name "workspace"] | Project [@name "project"] [@@deriving to_json] [@@compact_variants]
end

(** How a session stands in the list of sessions. *)
module Session_standing = struct
  type t = Needs_you [@name "needs-you"] | Running [@name "running"] | Done [@name "done"] | Failed [@name "failed"] | Stopped [@name "stopped"]
  [@@deriving to_json] [@@compact_variants]
end

(** A goal as the log tells it: its words, its token budget and branch once agents run it, and how it ended. *)
type goal = {
  id : string;
  text : string;
  budget : int;
  branch : string;
  ended : Ending.t;
  target : Target.t;
  turns : turn list;  (** The session's turns, oldest first: the goal's own words, then each follow-up. *)
  notes : note list;  (** Oldest first. *)
  made : string;  (** The widget its maker made last, or "". *)
  why : string;  (** In Markdown, why it could not start and how to fix that, or "". *)
  over : int;  (** The tokens its last turn went past the budget when that stopped it, else 0. *)
  touched : float;  (** When anything of it last happened. *)
  measured : measure option;  (** What its runs took, once one ended. *)
}

(** An Ask thread as the log tells it: its first question, how its newest one stands, and when. *)
type asking = { thread : string; title : string; standing : Session_standing.t; began : float; last : float }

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
        { folded with goals = folded.goals @ [ { id; text; budget = 0; branch = ""; ended = Not_ended; target = Unknown; turns = [ { number = 0; said = text; voice = Person; at = event.ts } ]; notes = []; made = ""; why = ""; over = 0; touched = event.ts; measured = None } ] }
    | Goal_followed { goal = Goal_id id; turn; text; target; _ } ->
        let voice = match target with Handed_off _ -> Handoff | To_goal | To_agent _ -> Person in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with ended = Not_ended; why = ""; over = 0; turns = g.turns @ [ { number = turn; said = text; voice; at = event.ts } ] } else g) folded.goals }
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
            | true -> List.map (fun (a : asking) -> if a.thread = thread then { a with standing = Running; last = event.ts } else a) folded.threads
            | false -> folded.threads @ [ { thread; title = text; standing = Running; began = event.ts; last = event.ts } ]);
          asked_threads = (key, thread) :: folded.asked_threads;
        }
    | Question_answered { question = Question_id key; _ } | Question_failed { question = Question_id key; _ } ->
        let standing : Session_standing.t = match event.body with Question_answered _ -> Done | _ -> Failed in
        Option.fold ~none:folded
          ~some:(fun thread -> { folded with threads = List.map (fun (a : asking) -> if a.thread = thread then { a with standing; last = event.ts } else a) folded.threads })
          (List.assoc_opt key folded.asked_threads)
    | Goal_routed { goal = Goal_id id; target; _ } ->
        let target : Target.t = match target with Workspace _ -> Workspace | Project -> Project in
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with target } else g) folded.goals }
    | Goal_launched { goal = Goal_id id; budget; branch; _ } ->
        { folded with goals = List.map (fun (g : goal) -> if g.id = id then { g with budget; branch } else g) folded.goals }
    | Goal_budget_raised { goal = Goal_id id; budget; _ } ->
        let line = Printf.sprintf "Budget raised to %s · continued" (match budget >= 1_000_000 with true -> Printf.sprintf "%gM" (float_of_int budget /. 1e6) | false -> Printf.sprintf "%dk" (budget / 1000)) in
        {
          folded with
          goals =
            List.map
              (fun (g : goal) -> if g.id = id then { g with budget; ended = Not_ended; why = ""; over = 0; notes = g.notes @ [ { after = latest_turn id; line; noted = event.ts } ] } else g)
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
        let ended : Ending.t =
          match ending with
          | Completed _ -> Done
          | Stopped -> Stopped
          | Over_budget _ -> Over_budget
          | No_work _ -> No_work
          | Plan_failed | Plan_empty | Isolation_failed _ | Plan_unreadable _ | Plan_unanswered _ -> Failed
          | Toolchain_missing _ -> No_toolchain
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
    | Agent_failed { agent = id; reason; _ } -> agent id (fun a -> { a with phase = Broke (Fault.of_reason reason) })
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
          | Command_proposal { title; _ } -> "add the command " ^ title
          | Teagent_question { question } -> question
          | App_rights { title; _ } -> "rights for " ^ title
          | Toolchain_switch { switch; _ } -> "use opam switch " ^ switch
          | Microphone_call _ -> "use the microphone"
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
        let agent = match author with By_agent (Agent_id id) -> id | By_person | By_widget _ | By_question _ -> "" in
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
    | Decision_answered { decision = Decision_id key; choice; _ } ->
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
    | Widget_failed { widget = Widget_id name; failure = Integration_off { integration; _ } | Integration_held { integration; _ } | Integration_failed { integration; _ } } ->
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
    | Session_set _ | Session_undone _ | Goal_arranged _ | Goal_unarranged _ | Question_arranged _ | Viewer_set _ | Layout_committed _ | Arrangement_committed _ | Device_paired _ | Device_asked _ | Device_declined _ | Device_revoked _
    | Push_subscribed _ | Push_unsubscribed _ | Workspace_built _ | Workspace_failed _ | Workspace_fell_back _ | Layer_proposed _ | Layer_accepted _
    | Layer_declined _ | Member_joined _ | Access_requested _ | Access_asked _ | Access_granted _ | Access_denied _ | Work_imported _ | Pull_landed _ | Pull_ruled _ | Pull_ended _
    | Review_ruled _ | Review_stood _ | Goal_asked _ | Invite_issued _ | Invite_revoked _ | Member_signed_in _ | Member_departed _ | Github_connected _
    | Design_shot _ | Design_critiqued _ | Log_repaired _ | Log_set_aside _ | Wheel_taken _ | Wheel_handed _ | Wheel_interjected _ | Wheel_let_in _ | Wheel_reached _ | Workspace_suggested _ | Chat_queued _ | Chat_queue_started _ | Chat_queue_finished _ | Chat_placed _ | Chat_moved _ | Worktree_retired _ | Run_asked _ | Run_answered _ | Capability_asked _ | Capability_answered _ | Integration_called _ | Widget_kept _ | Mount_online _ | Mount_offline _ | Machine_connected _ | Machine_disconnected _ | Agent_ran _ | Agent_noted _ | App_installed _ | App_updated _ | App_removed _ | Widget_aimed _ | Agent_acted _ | Question_acted _ | Question_planned _ | Question_helped _ | Question_widget _ | Question_widget_undone _ | Groom_changed _ | Question_widget_preview _ | Diff_file_ruled _ | Chat_appeared _ | Chat_vanished _ | Chat_access_granted _ | Chat_access_removed _ | Bar_placed _ | Chat_opener_set _ | Chat_handed _ | Chat_edits_chosen _ | Pull_review_opened _ | Pull_review_remarked _ | Pull_review_dropped _ | Pull_review_worded _ | Pull_review_sent _ | Room_opened _ | Room_joined _ | Room_roles _ | Room_narrowed _ | Room_task_written _ | Room_task_titled _ | Room_claimed _ | Room_said _ | Room_turn_began _ | Room_stepped _ | Room_acted _ | Room_edited _ | Room_spoke _ | Room_turn_ended _ | Room_caught_up _ | Room_checkpoint _ | Room_agents_set _ | Room_agent_paused _ | Room_agent_left _ | Room_owner_asked _ | Room_owner_answered _ | Room_spent _ | Browser_pinned _ | Browser_pin_resolved _ | Browser_driven _ | Clip_changed _ ->
        folded
  in
  List.fold_left settle
    { goals = []; authors = []; agents = []; waiting = []; trails = []; asked = []; staged = []; hosted = []; packed = []; threads = []; pinned = []; asked_threads = [] }
    events

(** The rows the log's sources answer a widget. *)
module Row = struct
  open Jsonkit.Primitives

  (** How an agent stands, as its row says it. *)
  module State = struct
    type t =
      | Needs_you [@name "needs-you"]
      | Unresponsive [@name "unresponsive"]
      | Queued [@name "queued"]
      | Running [@name "running"]
      | Done [@name "done"]
      | Failed [@name "failed"]
      | Stopped [@name "stopped"]
    [@@deriving to_json] [@@compact_variants]
  end

  (** What the person did with a staged change. *)
  module Verdict = struct
    type t =
      | Pending [@name "pending"]
      | Accepted [@name "accepted"]
      | Returned [@name "returned"]
      | Rejected [@name "rejected"]
      | Merged [@name "merged"]
      | Conflicted [@name "conflicted"]
    [@@deriving to_json] [@@compact_variants]
  end

  (** How a widget stands: where its file is, and whether it is built. *)
  module Built = struct
    type t =
      | Dropped [@name "dropped"]
      | Gone [@name "gone"]
      | Elsewhere [@name "elsewhere"]
      | Live [@name "live"]
      | Building [@name "building"]
      | Waiting [@name "waiting"]
      | Failed [@name "failed"]
    [@@deriving to_json] [@@compact_variants]
  end

  (** Whether a widget fills the screen or sits as a card. *)
  module Shape = struct
    type t = Screen [@name "screen"] | Card [@name "card"] [@@deriving to_json] [@@compact_variants]
  end

  (** How an interjection stands: waiting, let in, or reached its agent. *)
  module Interjected = struct
    type t = Waiting [@name "waiting"] | Let_in [@name "let-in"] | Reached [@name "reached"] [@@deriving to_json] [@@compact_variants]
  end

  (** A session of the list: a goal's, or an Ask thread's. *)
  module Kind = struct
    type t = Goal [@name "goal"] | Thread [@name "thread"] [@@deriving to_json] [@@compact_variants]
  end

  (** Why an agent broke and what to do next. *)
  type fault = { said : string; next : string } [@@deriving to_json]

  type agent = {
    id : string;
    title : string;
    role : string option; [@option]
    task : string;
    goal : string;
    parent : string;
    state : State.t;
    step : int;
    doing : string;
    tokens : int;
    counted : tally;
    since : float;
    turns : int;
    reading : string list;
    turn : int;
    fault : fault option; [@option]
    quiet : string;
  }
  [@@deriving to_json]

  type decision = { id : string; agent : string; title : string; waiting : string; options : string list } [@@deriving to_json]
  type turn = { number : int; text : string; voice : voice; at : float } [@@deriving to_json]
  type note = { after : int; text : string; at : float } [@@deriving to_json]
  type measured = { turns : int; input : int; cached : int; output : int; seconds : float } [@@deriving to_json]

  type goal = {
    id : string;
    text : string;
    turns : turn list;
    notes : note list;
    made : string;
    why : string;
    over : int;
    measured : measured option; [@option]
    budget : int;
    branch : string;
    ended : Ending.t;
    target : Target.t;
    agents : int;
    done_ : int; [@key "done"]
    failed : int;
    tokens : int;
  }
  [@@deriving to_json]

  type branch = { branch : string; worktree : string; goal : string; title : string; agent : string; agent_title : string [@key "agentTitle"] }
  [@@deriving to_json]

  type budget = { tokens : int; running : int; waiting : int } [@@deriving to_json]
  type file = { path : string; added : int; removed : int } [@@deriving to_json]
  type staged = { id : string; agent : string; claim : string; files : file list; verdict : Verdict.t; note : string } [@@deriving to_json]

  type widget = {
    name : string;
    built : Built.t;
    shape : Shape.t;
    path : string option; [@option] [@drop_default]
    recovery : Standing.recovery option; [@option] [@drop_default]
    integration : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type answer = { question : string; choice : string } [@@deriving to_json]
  type thought = { thinking : string; seconds : float } [@@deriving to_json]

  type trail = { agent : string; steps : string list; summary : string; rules : string list; changed : string list; answers : answer list; thoughts : thought list }
  [@@deriving to_json]

  type interjection = {
    interjection : string;
    by : Derived.Foreign.t;
    text : string;
    at : float;
    comment : string option; [@option]
    agent : string option; [@option]
    standing : Interjected.t;
    reached : string option; [@option]
  }
  [@@deriving to_json]

  type wheel = { goal : string; holder : Derived.Foreign.t option; [@option] interjections : interjection list } [@@deriving to_json]

  type session = {
    kind : Kind.t;
    id : string;
    title : string;
    standing : Session_standing.t;
    ended : Ending.t;
    target : Target.t;
    turns : int;
    pinned : bool;
    since : float;
  }
  [@@deriving to_json]
end

let sources ~standing events =
  let folded = fold events in
  let waits id = List.exists (fun (w : waiting) -> w.agent = id) folded.waiting in
  let state (a : agent) : Row.State.t =
    match (a.phase, a.silence) with
    | _ when waits a.id -> Needs_you
    | (Spawned | Working _), Unheard _ -> Unresponsive
    | Spawned, Heard -> Queued
    | Working _, Heard -> Running
    | Finished, _ -> Done
    | Broke _, _ -> Failed
    | Halted, _ -> Stopped
  in
  let rows to_json items = (Jsonkit.Primitives.list_to_json to_json items : Yojson.Basic.t :> Yojson.Safe.t) in
  let agents =
    List.map
      (fun (a : agent) : Row.agent ->
        let step, doing = match a.phase with Working { step; doing } -> (step, doing) | _ -> (0, "") in
        {
          id = a.id;
          title = a.title;
          role = Option.map (fun (role : Protocol.agent_role) -> match role with Widget_maker -> "Widget maker") a.role;
          task = a.task;
          goal = a.goal;
          parent = a.parent;
          state = state a;
          step;
          doing;
          tokens = a.tokens;
          counted = a.tally;
          since = a.since;
          turns = a.turns;
          reading = a.reading;
          turn = a.turn;
          fault = (match a.phase with Broke fault -> Some { said = fault.said; next = Fault.next_name fault.next } | Spawned | Working _ | Finished | Halted -> None);
          quiet =
            (match (a.phase, a.silence) with
            | (Finished | Broke _ | Halted), _ | _, Heard -> ""
            | (Spawned | Working _), Unheard Awaiting_model -> "It asked the model and no reply came."
            | (Spawned | Working _), Unheard (Awaiting_tool { tool }) -> "It called " ^ tool ^ " and no answer came."
            | (Spawned | Working _), Unheard Own_work -> "No model call or tool of it is open, and it did nothing.");
        })
      folded.agents
  in
  let count goal wanted = List.length (List.filter (fun a -> a.goal = goal && wanted a) folded.agents) in
  [
    ("agents", rows Row.agent_to_json agents);
    ( "decisions",
      rows Row.decision_to_json
        (List.map
           (fun (w : waiting) : Row.decision ->
             {
               id = w.key;
               agent = w.agent;
               title = w.title;
               waiting = (match w.kind with `Question _ -> "question" | `Review -> "review" | `Consent -> "consent" | `Conflict -> "conflict");
               options = (match w.kind with `Question options -> options | `Review | `Consent | `Conflict -> []);
             })
           folded.waiting) );
    ( "goals",
      rows Row.goal_to_json
        (List.map
           (fun ({ id = goal; text; budget; branch; ended; target; turns; notes; made; why; over; measured; _ } : goal) : Row.goal ->
             {
               id = goal;
               text;
               turns =
                 List.map
                   (fun (turn : turn) : Row.turn ->
                     { number = turn.number; text = turn.said; voice = turn.voice; at = turn.at })
                   turns;
               notes = List.map (fun (note : note) : Row.note -> { after = note.after; text = note.line; at = note.noted }) notes;
               made;
               why;
               over;
               measured =
                 Option.map
                   (fun (measure : measure) : Row.measured ->
                     { turns = measure.turns; input = measure.input; cached = measure.cached; output = measure.output; seconds = measure.seconds })
                   measured;
               budget;
               branch;
               ended;
               target;
               agents = count goal (fun _ -> true);
               done_ = count goal (fun a -> a.phase = Finished);
               failed = count goal (fun a -> match a.phase with Broke _ -> true | Spawned | Working _ | Finished | Halted -> false);
               tokens = List.fold_left (fun sum a -> if a.goal = goal then sum + a.tokens else sum) 0 folded.agents;
             })
           folded.goals) );
    ( "branches",
      let labelled ~branch ~goal ~title ~agent ~agent_title : Row.branch =
        {
          branch;
          worktree = (match String.split_on_char '/' branch with "teaide" :: (_ :: _ as name) -> ".teaide/worktrees/" ^ String.concat "/" name | _ -> "");
          goal;
          title;
          agent;
          agent_title;
        }
      in
      rows Row.branch_to_json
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
      (Row.budget_to_json
         {
           tokens = List.fold_left (fun sum a -> sum + a.tokens) 0 folded.agents;
           running = List.length (List.filter (fun a -> match state a with Running -> true | Needs_you | Unresponsive | Queued | Done | Failed | Stopped -> false) folded.agents);
           waiting = List.length folded.waiting;
         }
        :> Yojson.Safe.t) );
    ( "staged",
      rows Row.staged_to_json
        (List.map
           (fun (d : staged) : Row.staged ->
             let files =
               List.fold_left
                 (fun files (hunk : Protocol.hunk) ->
                   let { Staging.added; removed } = Staging.counted hunk in
                   match List.assoc_opt hunk.file files with
                   | Some (more, fewer) -> List.map (fun (file, counts) -> if file = hunk.file then (file, (more + added, fewer + removed)) else (file, counts)) files
                   | None -> files @ [ (hunk.file, (added, removed)) ])
                 [] d.hunks
             in
             {
               id = d.diff;
               agent = d.author;
               claim = d.claim;
               files = List.map (fun (path, (added, removed)) : Row.file -> { path; added; removed }) files;
               verdict =
                 (match d.verdict with
                 | Pending -> Pending
                 | Accepted -> Accepted
                 | Returned _ -> Returned
                 | Rejected -> Rejected
                 | Merged -> Merged
                 | Conflicted -> Conflicted);
               note = (match d.verdict with Returned note -> note | Pending | Accepted | Rejected | Merged | Conflicted -> "");
             })
           folded.staged) );
    ( "widgets",
      rows Row.widget_to_json
        (List.filter_map
           (fun (h : hosted) ->
             if List.mem h.name folded.packed then None
             else
               let widget (built : Row.Built.t) : Row.widget =
                 { name = h.name; built; shape = (match h.shape with `Screen -> Screen | `Card -> Card); path = None; recovery = None; integration = None }
               in
               Some
                 (match ((standing h : Standing.t), h.built) with
                 | Dropped, _ -> widget Dropped
                 | Gone gone, _ -> { (widget Gone) with path = Some gone.path; recovery = Some gone.recovery }
                 | Elsewhere elsewhere, _ -> { (widget Elsewhere) with path = Some elsewhere.path; recovery = Some elsewhere.recovery }
                 | Here, Live -> widget Live
                 | Here, Building -> widget Building
                 | Here, Waiting integration -> { (widget Waiting) with integration = Some integration }
                 | Here, Failed -> widget Failed))
           folded.hosted) );
    ( "trails",
      rows Row.trail_to_json
        (List.map
           (fun (t : trail) : Row.trail ->
             {
               agent = t.agent;
               steps = List.rev t.steps;
               summary = t.summary;
               rules = t.rules;
               changed = t.changed;
               answers = List.rev_map (fun (question, choice) : Row.answer -> { question; choice }) t.answers;
               thoughts = List.rev_map (fun (thinking, seconds) : Row.thought -> { thinking; seconds }) t.thoughts;
             })
           folded.trails) );
    ("evidence", `List (List.map Evidence.to_json (Evidence.of_events events)));
    ( "wheel",
      rows Row.wheel_to_json
        (List.map
           (fun (g : goal) : Row.wheel ->
             let wheel = Sessions.Wheel.of_events (Goal_id g.id) events in
             {
               goal = g.id;
               holder = Option.map (fun holder -> Derived.Foreign.Foreign (Protocol.steerer_to_json holder)) (Sessions.Wheel.holder wheel);
               interjections =
                 List.map
                   (fun (said : Sessions.Wheel.interjection) : Row.interjection ->
                     let (Protocol.Interjection_id id) = said.id in
                     {
                       interjection = id;
                       by = Foreign (Protocol.steerer_to_json said.by);
                       text = said.text;
                       at = said.at;
                       comment = (match said.source with Spoken -> None | From_comment { comment = Comment_id comment } -> Some comment);
                       agent = Option.map (fun (Protocol.Agent_id agent) -> agent) said.agent;
                       standing = (match said.standing with Waiting -> Waiting | Let_in _ -> Let_in | Reached _ -> Reached);
                       reached = (match said.standing with Reached (Agent_id agent) -> Some agent | Waiting | Let_in _ -> None);
                     })
                   (Sessions.Wheel.said wheel);
             })
           folded.goals) );
    ("pulls", `List (List.map (fun item -> (Inbox.Queue.Row.to_json (Inbox.Queue.row item) :> Yojson.Safe.t)) (Inbox.Queue.items (Inbox.Queue.of_events events))));
    ( "sessions",
      let pinned session = List.mem session folded.pinned in
      let goal_row (g : goal) =
        let mine = List.filter (fun (a : agent) -> a.goal = g.id) folded.agents in
        let standing : Session_standing.t =
          match (g.ended, List.exists (fun (a : agent) -> waits a.id) mine) with
          | Not_ended, true -> Needs_you
          | Not_ended, false -> Running
          | (Done | No_work), _ -> Done
          | Failed, _ -> Failed
          | (Stopped | Over_budget | No_toolchain), _ -> Stopped
        in
        ( (pinned (Protocol.Goal_session { goal = Goal_id g.id }), g.touched),
          ({
             kind = Goal;
             id = g.id;
             title = g.text;
             standing;
             ended = g.ended;
             target = g.target;
             turns = List.length g.turns;
             pinned = pinned (Protocol.Goal_session { goal = Goal_id g.id });
             since = g.touched;
           }
            : Row.session) )
      in
      let thread_row (a : asking) =
        ( (pinned (Protocol.Thread_session { conversation = Conversation_id a.thread }), a.last),
          ({
             kind = Thread;
             id = a.thread;
             title = a.title;
             standing = a.standing;
             ended = Not_ended;
             target = Unknown;
             turns = 0;
             pinned = pinned (Protocol.Thread_session { conversation = Conversation_id a.thread });
             since = a.last;
           }
            : Row.session) )
      in
      rows Row.session_to_json
        (List.map snd
           (List.stable_sort
              (fun ((first_pinned, first_since), _) ((second_pinned, second_since), _) ->
                match (first_pinned, second_pinned) with
                | true, false -> -1
                | false, true -> 1
                | true, true | false, false -> Float.compare second_since first_since)
              (List.map goal_row folded.goals @ List.map thread_row folded.threads))) );
    ]
