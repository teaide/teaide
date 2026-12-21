open Lwt.Syntax
open Jsonkit.Primitives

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

(** What the caller points the agents at, as it came: [Assist.Context] reads it, and names the item that is wrong. *)
module Pointers = struct
  type t = Pointers of Yojson.Basic.t

  let of_json json = Pointers json
  let to_json (Pointers json) = json
  let t_jsonschema = list_jsonschema (Derived.Keyed.t_jsonschema Derived.Foreign.t_jsonschema)
  let read pointers : Yojson.Safe.t = Option.fold ~none:`Null ~some:(fun (Pointers json) -> (json :> Yojson.Safe.t)) pointers
end

module Subject = Derived.One_of (struct
  type t = Protocol.subject_kind

  let all = Chat_api.Subject.kinds
  let to_string kind = Chat_api.Subject.kind_to_string kind
end)

(** Who calls a tool, as the core adds it. *)
type calling = { caller : Protocol.steerer } [@@deriving of_json]

type of_agents = { goal : string option [@option] [@description "Only the agents of this goal."] } [@@deriving json, jsonschema]
type of_either = { id : string [@description "An agent id (a3) or a goal id (g1)."] } [@@deriving json, jsonschema]
type of_goal = { goal : string [@description "A goal id, such as g12."] } [@@deriving json, jsonschema]
type of_thread = { thread : string [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."] } [@@deriving json, jsonschema]
type of_agent = { agent : string [@description "An agent id, such as a3."] } [@@deriving json, jsonschema]
type of_schedule = { schedule : string [@description "A schedule id, such as s40."] } [@@deriving json, jsonschema]
type of_interjection = { interjection : string [@description "An interjection id, such as i42."] } [@@deriving json, jsonschema]
type of_comment = { comment : string [@description "A comment id."] } [@@deriving json, jsonschema]
type of_viewer = { viewer : string [@description "The viewer's id, which the shell keeps per browser."] } [@@deriving json, jsonschema]

type of_feed = { viewer : string option [@option] [@description "The viewer's id, which the shell keeps per browser."] }
[@@deriving json, jsonschema]

(** A session, pinned or not: a goal, or else a thread. *)
type of_session = {
  goal : string option; [@option] [@description "A goal id, such as g12."]
  thread : string option; [@option] [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
}
[@@deriving json, jsonschema]

(** A goal's chat, or else a thread's. *)
type of_chat = {
  goal : string option; [@option] [@description "A goal id, such as g12, for a goal's chat."]
  thread : string option; [@option] [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
}
[@@deriving json, jsonschema]

type of_chat_file = {
  goal : string option; [@option] [@description "A goal id, such as g12, for a goal's chat."]
  thread : string option; [@option] [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  path : string; [@description "The file's path inside the checkout."]
}
[@@deriving json, jsonschema]

type searching = {
  goal : string option; [@option] [@description "A goal id, such as g12, for a goal's chat."]
  thread : string option; [@option] [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  query : Derived.Words.t; [@description "The text or name to find."]
  limit : int option; [@option] [@description "How many lines at most, 1 to 200; 40 by default."]
}
[@@deriving json, jsonschema]

type waiting_for = {
  goal : string; [@description "A goal id, such as g12."]
  seconds : int option; [@option] [@description "How long to wait, 1 to 600; 60 by default."]
}
[@@deriving json, jsonschema]

type starting = {
  text : string; [@description "What the agents should do."]
  context : Pointers.t option;
      [@option]
      [@description
        "What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, \
           first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: \
           commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, \
           tool, arguments} or {kind: goal, goal}."]
}
[@@deriving json, jsonschema]

type summoning = { text : string [@description "The words."] } [@@deriving json, jsonschema]

type asking = {
  question : string; [@description "What to find out about the project."]
  context : Pointers.t option;
      [@option]
      [@description
        "What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, \
           first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: \
           commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, \
           tool, arguments} or {kind: goal, goal}."]
}
[@@deriving json, jsonschema]

type replying = {
  thread : string; [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  text : string; [@description "The follow-up."]
  context : Pointers.t option;
      [@option]
      [@description
        "What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, \
           first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: \
           commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, \
           tool, arguments} or {kind: goal, goal}."]
}
[@@deriving json, jsonschema]

type listing = {
  query : string option; [@option] [@description "Words every listed thread contains."]
  state : Converse.listing option;
      [@option] [@description "Which threads: current (the default, pinned first), pinned, archived, shared or all."]
  limit : int option; [@option] [@description "At most this many; 50 by default."]
  worktree : string option;
      [@option]
      [@description "Only threads started in or linked to this worktree, relative to the main checkout: . or .teaide/worktrees/g3-a5."]
  branch : string option; [@option] [@description "Only threads started on or linked to this branch, such as main or teaide/g3-a5."]
}
[@@deriving json, jsonschema]

type sampling = { subject : Subject.t [@description "The subject's tag, such as file.changed."] } [@@deriving json, jsonschema]

type showing = {
  thread : string option; [@option] [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  commit : string option; [@option] [@description "A commit whose TeaIDE-Thread trailers name threads."]
}
[@@deriving json, jsonschema]

type forking = {
  thread : string; [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  turn : string; [@description "The turn to fork at, from thread."]
}
[@@deriving json, jsonschema]

type titling = {
  thread : string; [@description "A thread id, a ULID such as 01JDA1B2C3D4E5F6G7H8J9K0MN."]
  title : string; [@description "The new title."]
}
[@@deriving json, jsonschema]

type of_skill = { name : string [@description "The skill's name, such as carbon-design."] } [@@deriving json, jsonschema]

type of_skill_file = {
  name : string; [@description "The skill's name."]
  path : string; [@description "The file's path inside the skill, as skill lists it."]
}
[@@deriving json, jsonschema]

type of_rules = {
  path : string option; [@option] [@description "A file, such as app/api/posts/route.ts."]
  goal : string option; [@option] [@description "A goal id, such as g12."]
}
[@@deriving json, jsonschema]

type choice = On [@name "on"] | Off [@name "off"] [@@deriving json, jsonschema] [@@compact_variants]

type notifying = {
  viewer : string; [@description "The viewer's id, which the shell keeps per browser."]
  kind : Protocol.notice_kind; [@description "The kind of notice."]
  choice : choice; [@description "on or off."]
}
[@@deriving json, jsonschema]

type reading = {
  viewer : string; [@description "The viewer's id, which the shell keeps per browser."]
  seq : int; [@description "The newest notice read."]
}
[@@deriving json, jsonschema]

type mode = Goal [@name "goal"] | Ask [@name "ask"] [@@deriving json, jsonschema] [@@compact_variants]

type choosing = {
  viewer : string; [@description "The viewer's id, which the shell keeps per browser."]
  mode : mode; [@description "goal or ask."]
}
[@@deriving json, jsonschema]

type finding = { query : string option [@option] [@description "Words every listed session's title contains."] } [@@deriving json, jsonschema]
type keep = Here [@name "here"] [@@deriving json, jsonschema] [@@compact_variants]

type sending = {
  goal : string option; [@option] [@description "A goal id, such as g12."]
  agent : string option; [@option] [@description "An agent id, such as a3, to send it to that agent."]
  text : string; [@description "The person's words."]
  keep : keep option;
      [@option]
      [@description
        "here: follow up even when the words ask for another kind of work than the session's; left out, such words start nothing and answer elsewhere."]
  context : Pointers.t option;
      [@option]
      [@description
        "What to point the agents at: items such as {kind: file, path}, {kind: lines, path, first, last}, {kind: selection, path, \
           first, last, text}, {kind: symbol, name, path, line}, {kind: terminal, terminal}, {kind: output, terminal, text}, {kind: \
           commit, hash}, {kind: diff, path}, {kind: problem, path, line, message}, {kind: url, url}, {kind: result, integration, \
           tool, arguments} or {kind: goal, goal}."]
}
[@@deriving json, jsonschema]

type handing_wheel = {
  goal : string; [@description "A goal id, such as g12."]
  person : string; [@description "The person's handle on the roster."]
  name : string option; [@option] [@description "The person's name; the roster's is the one journaled."]
}
[@@deriving json, jsonschema]

type handing_off = {
  agent : string; [@description "The agent whose work goes on, such as a3."]
  text : string option; [@option] [@description "What the new agent should do next."]
  model : string option; [@option] [@description "The model the new agent runs on."]
}
[@@deriving json, jsonschema]

type place = Personal [@name "personal"] | Shared [@name "shared"] [@@deriving json, jsonschema] [@@compact_variants]

type setting = {
  goal : string; [@description "A goal id, such as g12."]
  model : string option; [@option] [@description "A model's name, or \"\" for the project's own."]
  budget : int option; [@option] [@description "The token budget of each turn."]
  allow : string list option; [@option] [@description "Every terminal command, by prefix, that runs without asking."]
  tools : string list option;
      [@option] [@description "Every integration tool, as integration.tool or integration.*, that runs without asking."]
  place : place option; [@option] [@description "Where a workspace goal's work lands."]
}
[@@deriving json, jsonschema]

type continuing = {
  goal : string; [@description "A goal id, such as g12."]
  budget : int; [@description "The goal's new token budget, above the tokens it spent."]
}
[@@deriving json, jsonschema]

type scheduling = {
  text : string; [@description "What the agents should do on each run."]
  every_minutes : int; [@description "Minutes between runs, at least 1."]
  runs : int option; [@option] [@description "Stop after this many runs; forever when left out."]
}
[@@deriving json, jsonschema]

(** A goal, an agent and a decision as the widgets' rows tell them, each read for what the tools here look at. *)
type goal_row = { id : string; text : string; tokens : int; budget : int; ended : string } [@@deriving of_json]

type agent_row = { id : string; goal : string } [@@deriving of_json]
type decision_row = { agent : string } [@@deriving of_json]
type session_row = { title : string } [@@deriving of_json]

(** What a session's settings let run without asking. *)
type autonomy = { allow : string list; tools : string list } [@@deriving of_json]

type settled = { settings : autonomy } [@@deriving of_json]

(** Why a call did nothing, with what its code needs beside it. *)
type refusal = {
  code : string;
  argument : string option; [@option] [@drop_default]
  goal : string option; [@option] [@drop_default]
  thread : string option; [@option] [@drop_default]
  turn : string option; [@option] [@drop_default]
  fault : Protocol.question_fault option; [@option] [@drop_default]
  subject : Subject.t option; [@option] [@drop_default]
  name : string option; [@option] [@drop_default]
  known : string list option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  bytes : int option; [@option] [@drop_default]
  schedule : string option; [@option] [@drop_default]
  every_minutes : int option; [@option] [@drop_default]
}
[@@deriving to_json]

type goals = { goals : Derived.Foreign.t } [@@deriving to_json]
type agents = { agents : Derived.Foreign.t list } [@@deriving to_json]
type waiting = { waiting : Derived.Foreign.t } [@@deriving to_json]
type timeline = { id : string; events : Derived.Foreign.t list } [@@deriving to_json]
type spent = { id : string; text : string; model : string option; tokens : int; budget : int; percent : int } [@@deriving to_json]
type usage = { tokens : int; goals : spent list } [@@deriving to_json]
type outcome = Running [@name "running"] | Needs_you [@name "needs_you"] | Ended [@name "ended"] [@@deriving to_json] [@@compact_variants]
type waited = { goal : Derived.Foreign.t; outcome : outcome; waiting : Derived.Foreign.t list } [@@deriving to_json]
type answered = { thread : string; turn : string; answer : string; sources : Protocol.citation list } [@@deriving to_json]
type described_subject = { tag : string; line : string; fields : Derived.Foreign.t } [@@deriving to_json]
type skill_row = { name : string; source : string; description : string; globs : string list; files : string list } [@@deriving to_json]
type hidden_skill = { name : string; source : string } [@@deriving to_json]
type rejected_skill = { source : string; folder : string; error : string } [@@deriving to_json]
type skills = { skills : skill_row list; hidden : hidden_skill list; rejected : rejected_skill list } [@@deriving to_json]
type skill = { name : string; source : string; description : string; text : string; files : string list } [@@deriving to_json]
type skill_file = { name : string; path : string; text : string } [@@deriving to_json]
type standing_of_question = Being_asked [@name "asking"] | Answered [@name "answered"] | Failed [@name "failed"] [@@deriving to_json] [@@compact_variants]

type question = {
  id : string;
  text : string;
  time : string;
  context : Protocol.context_item list;
  steps : string list;
  state : standing_of_question;
  answer : string option; [@option] [@drop_default]
  sources : Protocol.citation list option; [@option] [@drop_default]
  tokens : int option; [@option] [@drop_default]
  fault : Protocol.question_fault option; [@option] [@drop_default]
}
[@@deriving to_json]

type questions = { questions : question list } [@@deriving to_json]

(** A rule as it applies to a path, to an agent of a goal, or as the project keeps it. *)
type path_rule = { path : string; scope : Protocol.rule_scope; reason : Protocol.rule_reason; fit : Protocol.fit; bytes : int } [@@deriving to_json]

type agent_rule = { agent : string; task : string; path : string; scope : Protocol.rule_scope; reason : Protocol.rule_reason; fit : Protocol.fit }
[@@deriving to_json]

type project_rule = { path : string; scope : Protocol.rule_scope; bytes : int } [@@deriving to_json]
type rules_of_path = { path : string; rules : path_rule list } [@@deriving to_json]
type rules_of_goal = { goal : string; rules : agent_rule list } [@@deriving to_json]
type rules_of_project = { rules : project_rule list } [@@deriving to_json]
type notifications = { notifications : Assist.Notice.Shown.t list; unread : int; seen : int } [@@deriving to_json]
type seen = { seen : int } [@@deriving to_json]
type chosen_mode = { mode : mode } [@@deriving to_json]
type sessions = { sessions : Derived.Foreign.t list } [@@deriving to_json]
type followed = { goal : string; turn : int } [@@deriving to_json]
type interjected = { goal : string; interjection : string; queued : int option [@option] [@drop_default] } [@@deriving to_json]
type changed = { goal : string; setting : Protocol.session_setting } [@@deriving to_json]
type asked = { goal : string; decision : string } [@@deriving to_json]

type questioned = {
  goal : string;
  question : string;
  thread : string option; [@option] [@drop_default]
  turn : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type held = { goal : string; holder : string } [@@deriving to_json]
type undone = { goal : string; undone : Protocol.session_setting } [@@deriving to_json]
type progress = Finished [@name "finished"] | On_hold [@name "paused"] | Waiting [@name "waiting"] | Live [@name "active"] [@@deriving to_json] [@@compact_variants]

type schedule_row = {
  id : string;
  text : string;
  every_minutes : int;
  runs : int option;
  fired : int;
  state : progress;
  next : string option;
  last_goal : string option;
}
[@@deriving to_json]

type schedules = { schedules : schedule_row list } [@@deriving to_json]
type ran = { schedule : string; goal : string } [@@deriving to_json]

type code = { code : string } [@@deriving to_json]
type timeline_header = { seq : int; time : string; kind : string } [@@deriving to_json]
type journal_body = { payload : Derived.Foreign.t } [@@deriving of_json]
type journal_file = { file : string } [@@deriving of_json]
type sent_goal = { kind : string; goal : string } [@@deriving to_json]
type roster_chats = { chats : Derived.Foreign.t list } [@@deriving of_json]

type sent_reply = {
  questioned : questioned option; [@option] [@drop_default]
  followed : followed option; [@option] [@drop_default]
  interjected : interjected option; [@option] [@drop_default]
  started : of_goal option; [@option] [@drop_default]
  changed : changed option; [@option] [@drop_default]
  asked : asked option; [@option] [@drop_default]
  elsewhere : of_goal option; [@option] [@drop_default]
}
[@@deriving to_json]

let object_fields json =
  match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json with
  | Ok (Derived.Keyed.Keyed fields) -> fields
  | Error _ -> []

let extended (encoded : Yojson.Basic.t) fields =
  Derived.Keyed.to_json Derived.Foreign.to_json (Derived.Keyed.Keyed (object_fields (encoded :> Yojson.Safe.t) @ fields))

let problem refused =
  let fields =
    match Protocol.problem_to_json refused with
    | `List [ _; payload ] -> object_fields (payload : Yojson.Basic.t :> Yojson.Safe.t)
    | _ -> []
  in
  (extended (code_to_json { code = Protocol.problem_name refused }) fields :> Yojson.Safe.t)

let host log ~session ~project ~skills agents converse ~owner ~members ~answers hub =
  let foreign json = Derived.Foreign.Foreign (Yojson.Safe.to_basic json) in
  let rows key = Option.value ~default:`Null (List.assoc_opt key (Widgets.Rows.sources ~standing:(fun _ -> Widgets.Standing.Here) (Log.since log 0))) in
  let listed key = match rows key with `List rows -> rows | _ -> [] in
  let read of_json key =
    List.filter_map (fun row -> Result.fold ~ok:(fun read -> Some (foreign row, read)) ~error:(fun _ -> None) (Derived.read of_json row)) (listed key)
  in
  let ok json = Ok (json : Yojson.Basic.t :> Yojson.Safe.t) in
  let refusal code =
    {
      code;
      argument = None;
      goal = None;
      thread = None;
      turn = None;
      fault = None;
      subject = None;
      name = None;
      known = None;
      path = None;
      bytes = None;
      schedule = None;
      every_minutes = None;
    }
  in
  let refused refusal = Error (refusal_to_json refusal :> Yojson.Safe.t) in
  let missing argument = refused { (refusal "missing_argument") with argument = Some argument } in
  let told_goal (Protocol.Goal_id goal) = ok (of_goal_to_json { goal }) in
  let told_thread (Protocol.Conversation_id thread) = ok (of_thread_to_json { thread }) in
  let fire (s : schedule) =
    let firing : Protocol.firing =
      Result.fold ~ok:(fun goal -> Protocol.Started { goal }) ~error:(fun problem -> Protocol.Refused { problem }) (Agents.start agents ~where:Core_folder ~context:[] ~by:None s.text)
    in
    ignore (Log.append log ~session (Schedule_fired { schedule = Schedule_id s.id; firing }));
    firing
  in
  let schedule_row events (s : schedule) =
    let goal = function Protocol.Started { goal = Goal_id goal } -> Some goal | Refused _ -> None in
    let state, next =
      match (s.phase, standing events s) with
      | _, Spent -> (Finished, None)
      | Paused, (Due _ | Held _) -> (On_hold, None)
      | Active, Held { due; _ } -> (Waiting, Some (time due))
      | Active, Due due -> (Live, Some (time due))
    in
    {
      id = s.id;
      text = s.text;
      every_minutes = s.every_minutes;
      runs = s.runs;
      fired = List.length s.firings;
      state;
      next;
      last_goal = Option.bind (List.nth_opt s.firings 0) (fun (_, firing) -> goal firing);
    }
  in
  let scheduled id found =
    let events = Log.since log 0 in
    Option.fold
      ~none:(Lwt.return (refused { (refusal "unknown_schedule") with schedule = Some id }))
      ~some:(fun s -> found events s)
      (List.find_opt (fun (s : schedule) -> s.id = id) (schedules events))
  in
  let appended body answer =
    ignore (Log.append log ~session body);
    Lwt.return (ok answer)
  in
  let by = match (owner : Chat.Author.t) with Person { name; _ } -> name | Assistant { model } -> model in
  let caller given = Result.fold ~ok:(fun { caller } -> Some caller) ~error:(fun _ -> None) (Derived.read calling_of_json given) in
  let steering given act =
    Lwt.return (Option.fold ~none:(missing "caller") ~some:(fun by -> Result.fold ~ok ~error:(fun refused -> Error (problem refused)) (act by)) (caller given))
  in
  let sent = { questioned = None; followed = None; interjected = None; started = None; changed = None; asked = None; elsewhere = None } in
  let questioned ~goal ~question ~thread ~turn = sent_reply_to_json { sent with questioned = Some { goal; question; thread; turn } } in
  let told : Agents.sent -> Yojson.Basic.t = function
    | Followed { goal = Goal_id goal; turn } -> sent_reply_to_json { sent with followed = Some { goal; turn } }
    | Interjected { goal = Goal_id goal; interjection = Interjection_id interjection; entry } ->
        sent_reply_to_json { sent with interjected = Some { goal; interjection; queued = (match entry with Went_in -> None | Queued place -> Some place) } }
    | Started { goal = Goal_id goal } -> sent_reply_to_json { sent with started = Some { goal } }
    | Changed { goal = Goal_id goal; setting } -> sent_reply_to_json { sent with changed = Some { goal; setting } }
    | Asked { goal = Goal_id goal; decision = Decision_id decision } -> sent_reply_to_json { sent with asked = Some { goal; decision } }
    | Elsewhere { goal = Goal_id goal } -> sent_reply_to_json { sent with elsewhere = Some { goal } }
    | Questioned { goal = Goal_id goal; question } -> questioned ~goal ~question ~thread:None ~turn:None
  in
  let answering found result = Result.fold ~ok:found ~error:(fun refused -> Error (problem refused)) result in
  let kept given session go = Result.fold ~ok:(fun (_ : Backing.answering) -> go ()) ~error:(fun refused -> Lwt.return_error (problem refused)) (answers (caller given) session) in
  let marked pin ({ goal; thread } : of_session) ~given:_ =
    let mark session answer =
      Agents.mark agents session pin;
      answer
    in
    Lwt.return
      (match (goal, thread) with
      | Some goal, _ -> mark (Goal_session { goal = Goal_id goal }) (told_goal (Goal_id goal))
      | None, Some thread -> mark (Thread_session { conversation = Conversation_id thread }) (told_thread (Conversation_id thread))
      | None, None -> missing "goal or thread")
  in
  let resolved context found =
    Lwt.bind
      (match Assist.Context.parse (Pointers.read context) with
      | Error error -> Lwt.return_error error
      | Ok items -> Assist.Context.resolve ~project ~hub ~recall:(Converse.recall converse) log items)
      (function Ok context -> found context | Error (`Context error) -> Lwt.return_error (Assist.Context.json_of_error error))
  in
  let asked () ~given:_ =
    let events = Log.since log 0 in
    let question (event : Protocol.event) =
      match event.body with
      | Question_asked { question = Question_id id as question; text; items; _ } ->
          let later = List.filter (fun (later : Protocol.event) -> later.seq > event.seq) events in
          let steps =
            List.filter_map
              (fun (later : Protocol.event) ->
                match later.body with Question_step { question = asked; description; _ } when asked = question -> Some description | _ -> None)
              later
          in
          let unsettled =
            { id; text; time = time event.ts; context = items; steps; state = Being_asked; answer = None; sources = None; tokens = None; fault = None }
          in
          Some
            (Option.value ~default:unsettled
               (List.find_map
                  (fun (later : Protocol.event) ->
                    match later.body with
                    | Question_answered { question = asked; answer; sources; tokens; _ } when asked = question ->
                        Some { unsettled with state = Answered; answer = Some answer; sources = Some sources; tokens = Some tokens }
                    | Question_failed { question = asked; fault } when asked = question -> Some { unsettled with state = Failed; fault = Some fault }
                    | _ -> None)
                  later))
      | _ -> None
    in
    Lwt.return (ok (questions_to_json { questions = List.filter_map question events }))
  in
  let walked = ref (0., []) in
  let rules ({ path; goal } : of_rules) ~given:_ =
    let events = Log.since log 0 in
    let applied path =
      List.map
        (fun (applied : Assist.Rules.applied) : path_rule ->
          let given = Assist.Rules.to_protocol applied in
          { path = given.path; scope = given.scope; reason = given.reason; fit = given.fit; bytes = String.length applied.rule.body })
        (Assist.Rules.applying ~cap:Tuning.Caps.stock.rules ~touching:[ path ] (Assist.Rules.found ~project ~touching:[ path ]))
    in
    let given_to (agent, task) =
      let last =
        List.fold_left
          (fun last (event : Protocol.event) -> match event.body with Agent_ruled { agent = ruled; rules } when ruled = agent -> Some rules | _ -> last)
          None events
      in
      let (Protocol.Agent_id agent) = agent in
      List.map
        (fun ({ path; scope; reason; fit } : Protocol.rule_applied) -> { agent; task; path; scope; reason; fit })
        (Option.value ~default:[] last)
    in
    Lwt.return
      (match (path, goal) with
      | Some path, _ -> ok (rules_of_path_to_json { path; rules = applied path })
      | None, Some goal -> (
          let agents =
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with Agent_spawned { agent; goal = Goal_id owner; task; _ } when owner = goal -> Some (agent, task) | _ -> None)
              events
          in
          match agents with
          | [] -> refused { (refusal "unknown_goal") with goal = Some goal }
          | _ :: _ -> ok (rules_of_goal_to_json { goal; rules = List.concat_map given_to agents }))
      | None, None ->
          let now = Unix.gettimeofday () in
          let everywhere =
            match !walked with
            | stamp, found when now -. stamp < 5. -> found
            | _ ->
                let found = Assist.Rules.everywhere ~project in
                walked := (now, found);
                found
          in
          ok
            (rules_of_project_to_json
               {
                 rules =
                   List.map (fun (rule : Assist.Rules.t) -> { path = rule.path; scope = Assist.Rules.described rule; bytes = String.length rule.body }) everywhere;
               }))
  in
  let chatted (chat : of_chat) found =
    match (chat.goal, chat.thread) with
    | Some goal, _ -> found (Protocol.Goal_session { goal = Goal_id goal })
    | None, Some thread -> found (Protocol.Thread_session { conversation = Conversation_id thread })
    | None, None -> Lwt.return (missing "goal or thread")
  in
  let checked chat found =
    chatted chat (fun session -> Lwt.bind (Converse.checkout converse session) (Result.fold ~ok:found ~error:(fun refused -> Lwt.return_error (problem refused))))
  in
  let answered posting =
    Lwt.bind posting (function
      | Error refused -> Lwt.return_error (problem refused)
      | Ok ({ conversation = Conversation_id thread; turn; answer } : Converse.posted) ->
          Lwt.map
            (function
              | Ok ({ answer; sources; _ } : Agents.answered) -> ok (answered_to_json { thread; turn; answer; sources })
              | Error fault -> refused { (refusal "question_failed") with thread = Some thread; turn = Some turn; fault = Some fault })
            answer)
  in
  let set thread change = Lwt.map (answering (fun () -> told_thread (Conversation_id thread))) (Converse.set converse ~role:Owner ~author:owner (Conversation_id thread) change) in
  let changing change ({ thread } : of_thread) ~given:_ = set thread change in
  let timeline ({ id } : of_either) ~given:_ =
    let concerned = Hashtbl.create 8 in
    Hashtbl.replace concerned id ();
    let owned = [ "agent"; "diff"; "decision"; "consent" ] in
    let ids fields =
      List.filter_map
        (fun (key, value) ->
          match (key, Derived.Foreign.given value) with
          | ("agent" | "goal" | "diff" | "decision" | "consent" | "schedule"), `String id -> Some (key, id)
          | "asker", `List [ `String "agent"; `String id ] -> Some ("agent", id)
          | "firing", `List [ `String "started"; body ] -> (
              match Derived.read of_goal_of_json body with Ok { goal } -> Some ("goal", goal) | Error _ -> None)
          | _ -> None)
        fields
    in
    let flat fields =
      List.map
        (fun (key, foreign) ->
          let written =
            match Derived.Foreign.given foreign with
            | (`String _ | `Int _ | `Float _ | `Null) as value -> value
            | `List items when key = "hunks" ->
                `String (String.concat ", " (List.filter_map (fun item -> Result.to_option (Result.map (fun hunk -> hunk.file) (Derived.read journal_file_of_json item))) items))
            | other -> `String (Integration.Hub.clipped (Yojson.Safe.to_string other) 160)
          in
          (key, Derived.Foreign.taken written))
        fields
    in
    let row (event : Protocol.event) =
      let json = Protocol.event_to_json event in
      let kind = Protocol.event_kind event in
      let payload =
        match Derived.read journal_body_of_json json with Ok { payload } -> object_fields (Derived.Foreign.given payload) | Error _ -> []
      in
      let found = ids payload in
      match List.exists (fun (_, id) -> Hashtbl.mem concerned id) found with
      | false -> None
      | true ->
          List.iter (fun (key, id) -> if List.mem key owned || kind = "agent.spawned" && key = "agent" then Hashtbl.replace concerned id ()) found;
          Some (Derived.Foreign.of_json (extended (timeline_header_to_json { seq = event.seq; time = time event.ts; kind }) (flat payload)))
    in
    Lwt.return (ok (timeline_to_json { id; events = List.filter_map row (Log.since log 0) }))
  in
  let wait ({ goal; seconds } : waiting_for) ~given:_ =
    let deadline = Unix.gettimeofday () +. float_of_int (max 1 (min 600 (Option.value ~default:60 seconds))) in
    let looked () =
      let mine = List.filter_map (fun (_, (agent : agent_row)) -> if agent.goal = goal then Some agent.id else None) (read agent_row_of_json "agents") in
      let waiting = List.filter_map (fun (row, ({ agent } : decision_row)) -> if List.mem agent mine then Some row else None) (read decision_row_of_json "decisions") in
      Option.map
        (fun (found, (row : goal_row)) -> (found, row.ended, waiting))
        (List.find_opt (fun (_, (row : goal_row)) -> row.id = goal) (read goal_row_of_json "goals"))
    in
    let rec watch () =
      let last = Log.last log in
      match looked () with
      | None -> Lwt.return (refused { (refusal "unknown_goal") with goal = Some goal })
      | Some (found, ended, waiting) -> (
          let answer outcome = Lwt.return (ok (waited_to_json { goal = found; outcome; waiting })) in
          match (ended, waiting) with
          | "", [] when Unix.gettimeofday () < deadline ->
              let* () = Lwt.pick [ Lwt.map ignore (Log.after log last); Lwt_unix.sleep (deadline -. Unix.gettimeofday ()) ] in
              watch ()
          | "", [] -> answer Running
          | "", _ :: _ -> answer Needs_you
          | _, _ -> answer Ended)
    in
    watch ()
  in
  let usage () ~given:_ =
    let models =
      List.filter_map
        (fun (event : Protocol.event) -> match event.body with Goal_launched { goal = Goal_id goal; model; _ } -> Some (goal, model) | _ -> None)
        (Log.since log 0)
    in
    let spent (_, ({ id; text; tokens; budget; _ } : goal_row)) =
      { id; text; model = List.assoc_opt id models; tokens; budget; percent = (if budget > 0 then tokens * 100 / budget else 0) }
    in
    let goals = List.map spent (read goal_row_of_json "goals") in
    Lwt.return (ok (usage_to_json { tokens = List.fold_left (fun sum (goal : spent) -> sum + goal.tokens) 0 goals; goals }))
  in
  let threads ({ query; state; limit; worktree; branch } : listing) ~given:_ =
    Lwt.return_ok
      (Converse.listed converse
         {
           query;
           listing = Option.value ~default:Converse.Current state;
           worktree = Derived.Words.spoken worktree;
           branch = Derived.Words.spoken branch;
           limit = Option.value ~default:50 limit;
         })
  in
  let subjects () ~given:_ =
    let described kind =
      {
        tag = Chat_api.Subject.kind_to_string kind;
        line = Chat_api.Subject.line kind;
        fields = Foreign (Derived.Keyed.to_json string_to_json (Derived.Keyed.Keyed (Chat_api.Subject.fields kind)));
      }
    in
    Lwt.return (ok (list_to_json described_subject_to_json (List.map described Chat_api.Subject.kinds)))
  in
  let sampled ({ subject = One kind as subject } : sampling) ~given:_ =
    let* rows = Converse.chat_rows converse ~viewer:owner in
    let sessions =
      List.filter_map
        (fun row -> Result.to_option (Result.map (fun (row : Protocol.chat_row) -> row.session) (Derived.Foreign.read Protocol.chat_row_of_json row)))
        (match Derived.read roster_chats_of_json rows with Ok { chats } -> chats | Error _ -> [])
    in
    let rec sampled = function
      | [] -> Lwt.return (refused { (refusal "no_sample") with subject = Some subject })
      | session :: rest -> (
          let* thread = Converse.chat converse session in
          let changes =
            Result.fold ~error:(fun _ -> []) ~ok:(fun (changes : Protocol.chat_changes) -> changes.files)
              (Result.bind (Result.map_error (fun _ -> ()) (Converse.changes converse session)) (fun json -> Result.map_error (fun _ -> ()) (Protocol.chat_changes_parsed json)))
          in
          match Result.bind (Result.map_error (fun _ -> ()) thread) (fun json -> Result.map_error (fun _ -> ()) (Protocol.chat_thread_parsed json)) with
          | Error () -> sampled rest
          | Ok (thread : Protocol.chat_thread) ->
              let checkout = Option.fold ~none:"" ~some:(fun (place : Protocol.chat_location) -> place.checkout.path) thread.place in
              Option.fold ~none:(sampled rest)
                ~some:(fun subject -> Lwt.return_ok (Protocol.chat_subject_to_json subject :> Yojson.Safe.t))
                (List.find_opt
                   (fun subject -> Chat_api.Subject.kind subject = kind)
                   (List.concat_map (Chat_api.Subject.of_entry ~checkout ~changes) (List.rev thread.entries))))
    in
    sampled sessions
  in
  let filed ({ goal; thread; path } : of_chat_file) ~given:_ =
    checked { goal; thread } (fun files -> Lwt.return (answering (fun file -> Ok (Protocol.chat_file_to_json file :> Yojson.Safe.t)) (Chat_files.read files path)))
  in
  let searched ({ goal; thread; query; limit } : searching) ~given:_ =
    checked { goal; thread } (fun files ->
        Lwt.map
          (fun (searched : Code.Search.t) ->
            Ok
              (Protocol.chat_hits_to_json
                 {
                   hits = List.map (fun (hit : Code.Search.hit) : Protocol.chat_hit -> { file = hit.path; line = hit.line; snippet = hit.snippet }) searched.hits;
                   more = searched.more;
                 }
                :> Yojson.Safe.t))
          (Agents.found agents ~root:(Chat_files.root files) ~staged:(Chat_files.staged files)
             { query = Code.Search.query query; glob = None; limit = max 1 (min 200 (Option.value ~default:40 limit)) }))
  in
  let shown ({ thread; commit } : showing) ~given:_ =
    match (thread, commit) with
    | Some thread, _ -> Lwt.return (Result.map_error problem (Converse.shown converse (Conversation_id thread)))
    | None, Some commit -> Lwt.map Result.ok (Converse.cited converse ~commit)
    | None, None -> Lwt.return (missing "thread")
  in
  let skills_listed () ~given:_ =
    let catalog = Skills.Catalog.discover skills in
    let source (skill : Skills.Skill.t) = Skills.Skill.Source.to_string skill.source in
    let row (skill : Skills.Skill.t) : skill_row =
      {
        name = Skills.Skill.name skill;
        source = source skill;
        description = skill.manifest.description;
        globs = List.map Assist.Glob.text skill.manifest.globs;
        files = Skills.Skill.files skill;
      }
    in
    let rejected (rejected : Skills.Catalog.rejected) =
      {
        source = Skills.Skill.Source.to_string rejected.source;
        folder = Filename.basename rejected.folder;
        error =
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
          | Invalid (Bad_glob glob) -> "the glob " ^ glob ^ " does not parse");
      }
    in
    Lwt.return
      (ok
         (skills_to_json
            {
              skills = List.map row (Skills.Catalog.skills catalog);
              hidden = List.map (fun skill : hidden_skill -> { name = Skills.Skill.name skill; source = source skill }) (Skills.Catalog.hidden catalog);
              rejected = List.map rejected (Skills.Catalog.rejected catalog);
            }))
  in
  let skill_told ({ name } : of_skill) ~given:_ =
    let catalog = Skills.Catalog.discover skills in
    Lwt.return
      (Option.fold
         ~none:(refused { (refusal "unknown_skill") with name = Some name; known = Some (List.map Skills.Skill.name (Skills.Catalog.skills catalog)) })
         ~some:(fun (skill : Skills.Skill.t) ->
           ok
             (skill_to_json
                {
                  name;
                  source = Skills.Skill.Source.to_string skill.source;
                  description = skill.manifest.description;
                  text = skill.body;
                  files = Skills.Skill.files skill;
                }))
         (Skills.Catalog.find catalog name))
  in
  let skill_read ({ name; path } : of_skill_file) ~given:_ =
    Lwt.return
      (Option.fold
         ~none:(refused { (refusal "unknown_skill") with name = Some name })
         ~some:(fun skill ->
           Result.fold
             ~ok:(fun text -> ok (skill_file_to_json { name; path; text }))
             ~error:(fun (`Skill_file error) ->
               refused
                 (match (error : Skills.Skill.file_error) with
                 | Outside asked -> { (refusal "outside_skill") with path = Some asked }
                 | Absent asked -> { (refusal "no_such_file") with path = Some asked }
                 | Not_text asked -> { (refusal "not_text") with path = Some asked }
                 | Too_large { path; bytes } -> { (refusal "too_large") with path = Some path; bytes = Some bytes }))
             (Skills.Skill.file skill path))
         (Skills.Catalog.find (Skills.Catalog.discover skills) name))
  in
  let notified ({ viewer } : of_feed) ~given:_ =
    let events = Log.since log 0 in
    let feed = Assist.Notice.feed events in
    let state = Assist.Viewer.fold ~viewer:(Option.value ~default:"" viewer) events in
    Lwt.return
      (ok
         (notifications_to_json
            { notifications = Assist.Notice.shown events feed; unread = List.length (Assist.Viewer.unread state feed); seen = state.seen }))
  in
  let viewing viewer = Lwt.return_ok (Assist.Viewer.to_json (Assist.Viewer.fold ~viewer (Log.since log 0)) :> Yojson.Safe.t) in
  let notifying { viewer; kind; choice } ~given:_ =
    ignore (Log.append log ~session (Viewer_set { viewer; setting = Set_notify { kind; choice = (match choice with On -> Notify_on | Off -> Notify_off) } }));
    viewing viewer
  in
  let choosing ({ viewer; mode } : choosing) ~given:_ =
    appended (Viewer_set { viewer; setting = Set_mode { mode = (match mode with Goal -> Goal_mode | Ask -> Ask_mode) } }) (chosen_mode_to_json { mode })
  in
  let found ({ query } : finding) ~given:_ =
    let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.lowercase_ascii (Option.value ~default:"" query))) in
    let within title word =
      let n = String.length word in
      let rec at i = i + n <= String.length title && (String.sub title i n = word || at (i + 1)) in
      at 0
    in
    let matching ({ title } : session_row) = List.for_all (within (String.lowercase_ascii title)) words in
    Lwt.return
      (ok (sessions_to_json { sessions = List.filter_map (fun (row, session) -> if matching session then Some row else None) (read session_row_of_json "sessions") }))
  in
  let sent ({ goal; agent; text; keep; context } : sending) ~given =
    kept given (Option.map (fun goal -> Protocol.Goal_session { goal = Goal_id goal }) goal) @@ fun () ->
    resolved context (fun resolved ->
        let to_ =
          match (agent, goal) with
          | Some agent, _ -> Some (Agents.Agent (Agent_id agent))
          | None, Some goal -> Some (Agents.Goal (Goal_id goal))
          | None, None -> None
        in
        Option.fold
          ~none:(Lwt.return (missing "goal or agent"))
          ~some:(fun to_ ->
            match
              Agents.send agents ~by ~author:(caller given) ~context:resolved ~to_ ~mixed:(match keep with Some Here -> Agents.Keep_here | None -> Offer_new) text
            with
            | Error refused -> Lwt.return_error (problem refused)
            | Ok (Questioned { goal = Goal_id goal; question }) ->
                let items = match Pointers.read context with `List items -> items | _ -> [] in
                Lwt.map
                  (answering (fun ({ conversation = Conversation_id thread; turn; _ } : Converse.posted) ->
                       ok (questioned ~goal ~question ~thread:(Some thread) ~turn:(Some turn))))
                  (Converse.ask converse ~author:owner ~context:(`List (items @ [ (sent_goal_to_json { kind = "goal"; goal } :> Yojson.Safe.t) ])) question)
            | Ok sent -> Lwt.return (ok (told sent)))
          to_)
  in
  let wheel_handed ({ goal; person; _ } : handing_wheel) ~given =
    steering given (fun by ->
        Result.bind
          (Option.to_result ~none:(Protocol.Not_a_steerer { person })
             (List.find_opt (fun (member : Widgets.Host.member) -> member.handle = person && List.mem "steer" member.rights) (members ())))
          (fun (member : Widgets.Host.member) ->
            Result.map (fun () -> held_to_json { goal; holder = person }) (Agents.hand_wheel agents (Goal_id goal) ~by { person; name = member.name })))
  in
  let setting ({ goal; model; budget; allow; tools; place } : setting) ~given:_ =
    let goal = Protocol.Goal_id goal in
    let current =
      Result.fold ~ok:(fun { settings } -> settings) ~error:(fun _ -> { allow = []; tools = [] })
        (Result.bind (Result.map_error ignore (Agents.session agents goal)) (fun session -> Result.map_error ignore (Derived.read settled_of_json session)))
    in
    let setting : Protocol.session_setting option =
      match (model, budget, (allow, tools), place) with
      | Some "", _, _, _ -> Some (Uses_model { model = None })
      | Some model, _, _, _ -> Some (Uses_model { model = Some model })
      | None, Some budget, _, _ -> Some (Spends_up_to { budget })
      | None, None, (Some _, _ | _, Some _), _ ->
          Some (Runs_freely { commands = Option.value ~default:current.allow allow; tools = Option.value ~default:current.tools tools })
      | None, None, (None, None), Some Shared -> Some (Lands_in { place = Shared })
      | None, None, (None, None), Some Personal -> Some (Lands_in { place = Personal })
      | None, None, (None, None), None -> None
    in
    Lwt.return
      (Option.fold
         ~none:(missing "model, budget, allow, tools or place")
         ~some:(fun setting -> answering (fun sent -> ok (told sent)) (Agents.set agents ~by goal setting))
         setting)
  in
  let started_again ({ schedule } : of_schedule) ~given:_ =
    scheduled schedule (fun events s ->
        Lwt.return
          (match standing events s with
          | Spent -> refused { (refusal "schedule_finished") with schedule = Some s.id }
          | Held { goal; _ } -> refused { (refusal "schedule_running") with schedule = Some s.id; goal = Some goal }
          | Due _ -> (
              match fire s with
              | Started { goal = Goal_id goal } -> ok (ran_to_json { schedule = s.id; goal })
              | Refused { problem = refused } -> Error (problem refused))))
  in
  let scheduling ({ text; every_minutes; runs } : scheduling) ~given:_ =
    match every_minutes >= 1 with
    | false -> Lwt.return (refused { (refusal "invalid_interval") with every_minutes = Some every_minutes })
    | true ->
        let id = Printf.sprintf "s%d" (Log.last log + 1) in
        appended (Schedule_created { schedule = Schedule_id id; text; every_minutes; runs = Option.map (max 1) runs }) (of_schedule_to_json { schedule = id })
  in
  let journaled body ({ schedule } : of_schedule) ~given:_ = scheduled schedule (fun _ s -> appended (body (Protocol.Schedule_id s.id)) (of_schedule_to_json { schedule = s.id })) in
  let of_goal = { Derived.schema = of_goal_jsonschema; of_json = of_goal_of_json } in
  let of_thread = { Derived.schema = of_thread_jsonschema; of_json = of_thread_of_json } in
  let of_chat = { Derived.schema = of_chat_jsonschema; of_json = of_chat_of_json } in
  let of_schedule = { Derived.schema = of_schedule_jsonschema; of_json = of_schedule_of_json } in
  let of_session = { Derived.schema = of_session_jsonschema; of_json = of_session_of_json } in
  let tools =
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"goals"
        ~about:
          "Every goal: its text, agents, how many are done or failed, the tokens spent, its budget and whether it ended."
        Reads Derived.nothing (fun () ~given:_ -> Lwt.return (ok (goals_to_json { goals = foreign (rows "goals") })));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"agents"
        ~about:"Every agent, or only those of one goal: its task, state, current step and tokens."
        Reads { schema = of_agents_jsonschema; of_json = of_agents_of_json } (fun ({ goal } : of_agents) ~given:_ ->
          let mine ({ goal = its; _ } : agent_row) = Option.fold ~none:true ~some:(String.equal its) goal in
          Lwt.return (ok (agents_to_json { agents = List.filter_map (fun (row, agent) -> if mine agent then Some row else None) (read agent_row_of_json "agents") })));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"waiting"
        ~about:"What waits for the person in the review queue: questions, diffs, consents and merge conflicts."
        Reads Derived.nothing (fun () ~given:_ -> Lwt.return (ok (waiting_to_json { waiting = foreign (rows "decisions") })));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"timeline"
        ~about:
          "The log of one agent or goal: steps, files touched, questions, diffs, consents, merges and how it ended."
        Reads { schema = of_either_jsonschema; of_json = of_either_of_json } timeline;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"usage"
        ~about:"Tokens spent: in total and per goal, against each goal's budget, with the model that ran it."
        Reads Derived.nothing usage;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"wait"
        ~about:"Waits until a goal ends or something of it waits for the person, at most the given seconds."
        Reads { schema = waiting_for_jsonschema; of_json = waiting_for_of_json } wait;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"start_goal"
        ~about:"Starts a goal: a planner splits it into parts and an agent per part works in its own worktree."
        Changes { schema = starting_jsonschema; of_json = starting_of_json } (fun ({ text; context } : starting) ~given ->
          kept given None @@ fun () ->
          resolved context (fun context -> Lwt.return (answering told_goal (Agents.start agents ~where:Core_folder ~context ~by:(caller given) text))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"summon"
        ~about:
          "Shows, hides or moves a panel of TeaIDE by its name, as the start prompt does (show integrations, покажи интеграции); other words start nothing and answer not_a_summon."
        Changes { schema = summoning_jsonschema; of_json = summoning_of_json } (fun ({ text } : summoning) ~given ->
          Lwt.return (Option.fold ~none:(refused (refusal "not_a_summon")) ~some:(answering told_goal) (Agents.summon agents ~by:(caller given) text)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"ask"
        ~about:
          "Answers a question about the project from a read-only session, as the first turn of a new thread: it reads and searches, changes nothing and starts no goal."
        Changes { schema = asking_jsonschema; of_json = asking_of_json } (fun ({ question; context } : asking) ~given ->
          kept given None @@ fun () ->
          answered (Converse.ask converse ~author:owner ~context:(Pointers.read context) question));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"reply"
        ~about:
          "Follows up in a thread: the earlier turns, newest kept, go to a new read-only session that answers."
        Changes { schema = replying_jsonschema; of_json = replying_of_json } (fun ({ thread; text; context } : replying) ~given ->
          kept given (Some (Thread_session { conversation = Conversation_id thread })) @@ fun () ->
          answered (Converse.reply converse ~author:owner ~context:(Pointers.read context) (Conversation_id thread) text));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"threads"
        ~about:
          "Ask threads, newest first: title, who started and wrote in each, the worktree and branch each started on and the agent worktrees linked to it, turns, whether pinned, archived or shared, and every worktree with threads."
        Reads { schema = listing_jsonschema; of_json = listing_of_json } threads;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chats"
        ~about:
          "Every goal and Ask thread as one chat, newest first: its session, title, and where it stands (needs you with the decision it waits on, working with its current step, done, failed or idle), and its place: the project and the checkout its next turns run in, and how it was filed. A goal started from a thread is that thread's."
        Reads Derived.nothing (fun () ~given:_ -> Lwt.map Result.ok (Converse.chat_rows converse ~viewer:owner));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"projects"
        ~about:
          "The projects of this machine a chat can be in, each with its checkouts: this one, General, and every project opened here; each checkout with its branch or commit and whether TeaIDE made it for a chat or it is the person's."
        Reads Derived.nothing (fun () ~given:_ -> Lwt.map Result.ok (Converse.projects converse));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"window"
        ~about:
          "Every project's chats on this machine for one window, as [chats] lists them: this project's, the other projects' as their cores last listed them, each chat once, in the project it was last filed into."
        Reads Derived.nothing (fun () ~given:_ -> Lwt.map Result.ok (Converse.window converse ~viewer:owner));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat"
        ~about:
          "One chat's thread: where it stands and, in order, the person's words, the finished steps, the answers, the widgets made."
        Reads of_chat (fun chat ~given:_ -> chatted chat (fun session -> Lwt.map (Result.map_error problem) (Converse.chat converse session)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"changes"
        ~about:
          "What one chat's agents changed, file by file: each file's diff, whether it was added, modified or deleted, its text before and after, and whether the person accepted it, discarded it or has not decided yet; and whether the chat's edits on disk are reviewed file by file or trusted (asked, file_by_file, trusted_chat, trusted_all)."
        Reads of_chat (fun chat ~given:_ -> chatted chat (fun session -> Lwt.return (Result.map_error problem (Converse.changes converse session))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat_tree"
        ~about:
          "Every file of the checkout one chat works in, as git sees it, with the files its agents added, and their folders: each with its path, name, depth and kind, a folder right before what it holds."
        Reads of_chat (fun chat ~given:_ -> checked chat (fun files -> Lwt.return_ok (Protocol.chat_tree_to_json (Chat_files.tree files) :> Yojson.Safe.t)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat_subjects"
        ~about:
          "The Chat API's subjects (docs/apps.md, llms.txt § Chat API): what each chat line is about, as a widget that claims it in app.json receives it, with each field and the line that carries it."
        Reads Derived.nothing subjects;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat_sample"
        ~about:
          "A real subject of one kind from the person's chats, the newest first, as a widget receives it: put it in a replay test's feed of chat.opened."
        Reads { schema = sampling_jsonschema; of_json = sampling_of_json } sampled;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat_file"
        ~about:"The text of one file of the checkout one chat works in, as it is on disk."
        Reads { schema = of_chat_file_jsonschema; of_json = of_chat_file_of_json } filed;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"chat_search"
        ~about:
          "Searches the files of the checkout one chat works in, with the changes its agents made and the person has not discarded read in place of the files on disk: the lines found with their file and line, at most the limit, and how many more."
        Reads { schema = searching_jsonschema; of_json = searching_of_json } searched;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"thread"
        ~about:
          "One thread: every turn with its author, the answers with their sources, what is being answered now, and its settings; or the threads a commit names in its TeaIDE-Thread trailers."
        Reads { schema = showing_jsonschema; of_json = showing_of_json } shown;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"fork"
        ~about:
          "Starts a new thread from another at one of its turns: the turns up to it are copied, the original stays as it is."
        Changes { schema = forking_jsonschema; of_json = forking_of_json } (fun ({ thread; turn } : forking) ~given:_ ->
          Lwt.return (answering told_thread (Converse.fork converse ~author:owner (Conversation_id thread) ~turn)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"rename"
        ~about:"Gives a thread a title."
        Changes { schema = titling_jsonschema; of_json = titling_of_json } (fun ({ thread; title } : titling) ~given:_ -> set thread (Set_title { title }));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"pin"
        ~about:"Pins a thread to the top of the list on this checkout."
        Changes of_thread (changing Set_pinned);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"unpin"
        ~about:"Unpins a thread."
        Changes of_thread (changing Set_unpinned);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"archive"
        ~about:"Archives a thread on this checkout: it leaves the current list and stays searchable."
        Changes of_thread (changing Set_archived);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"restore"
        ~about:"Brings an archived thread back to the current list."
        Changes of_thread (changing Set_restored);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"share"
        ~about:
          "Shares a thread: it is written to .teaide/threads/ for git, with known secrets redacted; refused while anything token-shaped remains."
        Changes of_thread (changing Set_shared);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"unshare"
        ~about:
          "Makes a thread private again and removes its file from .teaide/threads/; copies others already pulled stay theirs."
        Changes of_thread (changing Set_private);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"delete"
        ~about:
          "Deletes a thread. The person who started it deletes it everywhere it is shared; anyone else only hides it on this checkout."
        Changes of_thread (changing Set_deleted);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"export"
        ~about:"A thread as a Markdown document."
        Reads of_thread (fun ({ thread } : of_thread) ~given:_ -> Lwt.return (Result.map_error problem (Converse.exported converse (Conversation_id thread))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"skills"
        ~about:
          "Every skill agents can read: its name, description, where it comes from and its files; the skills a later place hides; folders that are not skills and why."
        Reads Derived.nothing skills_listed;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"skill"
        ~about:
          "One skill to read before the work it describes: its SKILL.md text and the files beside it, which skill_file reads."
        Reads { schema = of_skill_jsonschema; of_json = of_skill_of_json } skill_told;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"skill_file"
        ~about:
          "A file of a skill, by its path inside the skill's folder, such as reference/tokens.md. Text only; nothing outside the skill's folder."
        Reads { schema = of_skill_file_jsonschema; of_json = of_skill_file_of_json } skill_read;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"questions"
        ~about:
          "Every question asked in Ask mode: its text, context, steps, and the answer with its sources or why it failed."
        Reads Derived.nothing asked;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"rules"
        ~about:
          "Which project rules apply, and why: to a path, to the agents of a goal, or every rule in the project."
        Reads { schema = of_rules_jsonschema; of_json = of_rules_of_json } rules;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"notifications"
        ~about:
          "What the person heard about: questions, consents, diffs, conflicts, agents finishing or failing, goals ending, answers."
        Reads { schema = of_feed_jsonschema; of_json = of_feed_of_json } notified;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"viewer"
        ~about:
          "What one viewer chose: Ask or Goal in the command line, which notices reach them, and how far they read."
        Reads { schema = of_viewer_jsonschema; of_json = of_viewer_of_json } (fun ({ viewer } : of_viewer) ~given:_ -> viewing viewer);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"notify"
        ~about:"Turns one kind of notice on or off for a viewer."
        Changes { schema = notifying_jsonschema; of_json = notifying_of_json } notifying;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"mark_read"
        ~about:"Marks the notices up to a sequence number as read for a viewer."
        Changes { schema = reading_jsonschema; of_json = reading_of_json } (fun ({ viewer; seq } : reading) ~given:_ -> appended (Viewer_set { viewer; setting = Set_seen { seq } }) (seen_to_json { seen = seq }));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"set_mode"
        ~about:"Chooses whether a viewer's command line asks questions or starts goals."
        Changes { schema = choosing_jsonschema; of_json = choosing_of_json } choosing;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"sessions"
        ~about:
          "Every goal and Ask thread as a session to go on with, pinned first, then the newest: its title, kind, where it stands (running, needs-you, done, failed, stopped), its turns and whether it is pinned."
        Reads { schema = finding_jsonschema; of_json = finding_of_json } found;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"session"
        ~about:
          "One goal's session: where it stands, its turns, the settings it runs with (model, budget, what runs without asking, where its work lands) and the change an undo takes back."
        Reads of_goal (fun ({ goal } : of_goal) ~given:_ -> Lwt.return (Result.map_error problem (Agents.session agents (Goal_id goal))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"send"
        ~about:
          "Sends the person's words to a session: a follow-up to a goal (or, @title first, to one of its agents) that goes on with its target, place, branch and worktree after any ending; or a change of its settings in plain words, such as use a cheaper model, raise the budget to 2M, let it run tests without asking."
        Changes { schema = sending_jsonschema; of_json = sending_of_json } sent;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"take_wheel"
        ~about:
          "Takes the wheel of a running goal: the caller's words then go straight to its agents, and others' wait for the caller to let them in."
        Changes of_goal (fun ({ goal } : of_goal) ~given ->
          steering given (fun by -> Result.map (fun () -> of_goal_to_json { goal }) (Agents.take_wheel agents (Goal_id goal) ~by)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"hand_wheel"
        ~about:
          "Hands the wheel of a running goal, which the caller holds, to a member with the steer right, here or not: it waits in their name until they arrive."
        Changes { schema = handing_wheel_jsonschema; of_json = handing_wheel_of_json } wheel_handed;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"let_in"
        ~about:"Lets a waiting interjection in to the running agent; only the person at the wheel lets words in."
        Changes { schema = of_interjection_jsonschema; of_json = of_interjection_of_json } (fun ({ interjection } : of_interjection) ~given ->
          steering given (fun by -> Result.map (fun () -> of_interjection_to_json { interjection }) (Agents.let_in agents ~by (Interjection_id interjection))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"instruct"
        ~about:
          "Turns a comment on a change's line into an instruction to the agent that wrote the change: into the wheel's queue while its goal runs, else a follow-up."
        Changes { schema = of_comment_jsonschema; of_json = of_comment_of_json } (fun ({ comment } : of_comment) ~given -> steering given (fun by -> Result.map told (Agents.instruct agents ~by (Comment_id comment))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"hand_off"
        ~about:
          "Hands an agent's work to a new agent of the same goal, with what the first one was given and did, and the model named if any."
        Changes { schema = handing_off_jsonschema; of_json = handing_off_of_json } (fun ({ agent; text; model } : handing_off) ~given:_ ->
          Lwt.return
            (answering
               (fun sent -> ok (told sent))
               (Agents.hand_off agents ~context:[] (Agent_id agent) ~model (Option.value ~default:"Go on with this task from where it stands." text))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"rewind"
        ~about:
          "Takes back a session's latest follow-up once it ended: the changes it merged leave the goal's branch, a widget it changed goes back to how it was, and its conversation leaves the session."
        Changes of_goal (fun ({ goal } : of_goal) ~given:_ -> Lwt.map (answering (fun turn -> ok (followed_to_json { goal; turn }))) (Agents.rewind agents (Goal_id goal)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"set"
        ~about:
          "Changes one setting of a session, journaled and undoable: model (\"\" for the project's), budget, allow (the terminal commands that run without asking), tools (integration.tool or integration.* that run without asking), or place. Letting more run without asking waits for the person's yes."
        Changes { schema = setting_jsonschema; of_json = setting_of_json } setting;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"undo_setting"
        ~about:"Takes back the newest change of a session's settings."
        Changes of_goal (fun ({ goal } : of_goal) ~given:_ ->
          Lwt.return (answering (fun undone -> ok (undone_to_json { goal; undone })) (Agents.undo_setting agents ~by (Goal_id goal))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"undo_arrangement"
        ~about:
          "Takes back what a goal changed in the person's arrangement of TeaIDE: the docks, views and layouts go back to how they were."
        Changes of_goal (fun ({ goal } : of_goal) ~given:_ ->
          Lwt.map (answering (fun () -> told_goal (Goal_id goal))) (Agents.unarrange agents (Goal_id goal)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"pin_session"
        ~about:"Pins a session, a goal or an Ask thread, to the top of the sessions list."
        Changes of_session (marked Pinned_session);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"unpin_session"
        ~about:"Unpins a session."
        Changes of_session (marked Unpinned_session);
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"stop_goal"
        ~about:"Stops a running goal and all of its agents."
        Changes of_goal (fun ({ goal } : of_goal) ~given:_ -> Lwt.return (answering (fun () -> told_goal (Goal_id goal)) (Agents.stop_goal agents (Goal_id goal))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"continue"
        ~about:
          "Goes on with a goal its token budget stopped, under a larger budget for that goal alone: each agent the budget stopped resumes in its own worktree from its journal, and parts never begun start."
        Changes { schema = continuing_jsonschema; of_json = continuing_of_json } (fun ({ goal; budget } as continued : continuing) ~given ->
          kept given (Some (Goal_session { goal = Goal_id goal })) @@ fun () ->
          Lwt.return (answering (fun () -> ok (continuing_to_json continued)) (Agents.continue_goal agents ~by (Goal_id goal) ~budget)));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"stop_agent"
        ~about:"Stops one running agent."
        Changes { schema = of_agent_jsonschema; of_json = of_agent_of_json } (fun ({ agent } as stopped : of_agent) ~given:_ -> Lwt.return (answering (fun () -> ok (of_agent_to_json stopped)) (Agents.stop_agent agents (Agent_id agent))));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"schedules"
        ~about:
          "Every scheduled goal: its text, interval, runs so far, state, when it next starts and its last goal."
        Reads Derived.nothing (fun () ~given:_ ->
          let events = Log.since log 0 in
          Lwt.return (ok (schedules_to_json { schedules = List.map (schedule_row events) (schedules events) })));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"schedule_goal"
        ~about:
          "Starts the same goal again every given number of minutes, a new goal each time, until it has run the given times."
        Changes { schema = scheduling_jsonschema; of_json = scheduling_of_json } scheduling;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"pause_schedule"
        ~about:"Pauses a schedule; it starts no goal until resumed."
        Changes of_schedule (journaled (fun schedule -> Schedule_paused { schedule }));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"resume_schedule"
        ~about:"Resumes a paused schedule."
        Changes of_schedule (journaled (fun schedule -> Schedule_resumed { schedule }));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"delete_schedule"
        ~about:"Deletes a schedule; goals it started keep running."
        Changes of_schedule (journaled (fun schedule -> Schedule_deleted { schedule }));
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"run_schedule"
        ~about:"Starts a schedule's goal now, as one of its runs."
        Changes of_schedule started_again;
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
