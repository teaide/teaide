(** Goals that real teagent agents work on. The first program of a goal is a planner that splits
    it into parts; an agent per part works in a git worktree of its own and merges what the
    person accepts into the goal's branch. Questions, diffs, consent and merge conflicts wait for
    the person in the log, and tokens count against the goal's budget. *)

type t

(** Where arrangement words land: the store, the person, the layout a fresh shell shows, and what the core sees now
    besides the journal, for the self map. *)
type arranging = { layouts : Layout.Store.t; person : Protocol.person_id; first : string; seen : unit -> Self.Catalogue.seen }

val widest : project:string -> Integration.Hub.t -> Servers.Mounts.t -> Os.t

(** teagent's prompt [system] with the signatures of the [unlisted] modules of [os] left out; they still compile. *)
val listed : unlisted:string list -> Os.t -> string -> string

val create :
  ?widget_host:Widgets.Host.t ->
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  toolchain:Toolchain.t ->
  hub:Integration.Hub.t ->
  skills:Skills.Catalog.roots ->
  studio:Studio.t ->
  core:Servers.Core.t ->
  sight:(Protocol.widget_id -> Widgets.Host.sighting option Lwt.t) ->
  outlines:(unit -> string list) ->
  thoughts:Widgets.Thoughts.t ->
  person:string ->
  arranged:arranging Lwt.t ->
  machines:Machines.Registry.t ->
  t

(** Hosts [code.search] and [code.symbol] as the core's [code] integration, over the project, and keeps the project's
    code index: brought up to date in [.teaide/index/] once the integrations connect and every 20 s, and given the
    language servers' symbols. An agent's own call searches its worktree with the changes
    it staged, and only when its OS offers reading or searching the project, never in a hidden mount. Hosts the self
    map as the [ui] integration too ([list], [resolve], [entry], [open]; docs/self.md step 5): an agent's call reads the
    map narrowed for its OS, and its [open] waits for the person's consent; a shell's [open] is refused. *)
val host : t -> (unit, [> `Hub of Integration.Hub.problem ]) result

val undo_widget : t -> question:Protocol.question_id -> widget:Protocol.widget_id -> (unit, Protocol.problem) result Lwt.t

(** The thread a question belongs to, the turn that asks it, and how its turn meets a runtime that keeps sessions. *)
type thread = { conversation : Protocol.conversation_id; turn : string; native : Native_session.next }

(** What a question found: the answer in Markdown, the files it rests on, the tokens it took, the model that wrote it,
    where it left the chat's session in a runtime that keeps its own, and the dollars that runtime estimated. *)
type answered = {
  answer : string;
  sources : Protocol.citation list;
  tokens : int;
  model : string;
  native : Native_session.place option;
  cost : float option;
}

val answering :
  Integration.Hub.t ->
  apis:Api.t list ->
  standing:Capability.standing ref ->
  asked:(Device.question -> Device.consent Lwt.t) ->
  Device.question ->
  Device.consent Lwt.t

(** Where a goal's or a question's agents work: the core's own folder, or the checkout of its project a chat runs in. *)
type where = Core_folder | Checkout of Projects.Checkout.t

(** A model's move of its chat into a project, and the words its turn goes on with there. *)
type moving = {
  thread : Protocol.conversation_id;
  into : Projects.Lookup.destination;
  handed : Projects.Places.message;
  taken : string option;  (** The thread's turn a question answers; the project answers it again. *)
}

(** Where a move left the chat: in the project named, or already there. *)
type moved_chat =
  | Moved_into of string
  | Already_in of string
  | Checked_out_in of { project : string; path : string }  (** In its project already, now in another of its checkouts. *)

(** A chat's turn that starts work on the person's words. *)
type working = { thread : Protocol.conversation_id; kind : Projects.Lookup.work; asked : Projects.Places.message }

(** A model's ask to move its chat into a new worktree of the chat's project. *)
type branching = { thread : Protocol.conversation_id; worktree : Projects.Lookup.worktree }

(** A model's ask to remove a worktree of its chat's project, by its folder. *)
type unbranching = { thread : Protocol.conversation_id; path : string }

(** A model's part in its chat's review of a pull request: opening it, or what it would say. *)
type review_part = Opens of Pull_link.t | Suggests of Projects.Lookup.suggestion

type reviewing = { thread : Protocol.conversation_id; part : review_part }

(** What came of it: the pull request in its worktree, or how many comments the review took and why others were not taken. *)
type reviewed = Pull_opened of Protocol.pulled | Review_grown of { taken : int; left : string list }

(** A model's ask to have its chat's task thought through by two models, with the words it is about. *)
type grooming = { thread : Protocol.conversation_id; turn : string; wish : Projects.Lookup.groom; asked : string }

(** A model's ask to put its chat on another model, by the turn it answers and the words the person called it. *)
type switching = { thread : Protocol.conversation_id; turn : string; model : string }

(** The model the chat is on, by name: it was already, or it goes on with the turn's words once the turn ends. *)
type switched = Already_on of string | Switched_to of string

(** Helpers a chat's turn asks for, by the turn they are for: the first and the rest. *)
type crew = { thread : Protocol.conversation_id; turn : string; first : Projects.Lookup.helper; rest : Projects.Lookup.helper list }

(** A helper with its model found: its name in the chat, its task, the model by name and brand, and what it runs on. *)
type hired = { called : string; task : string; named : string; brand : string; hired : Model.t }

val wire :
  t ->
  move:(moving -> (moved_chat, string) result Lwt.t) ->
  work:(working -> (unit, string) result Lwt.t) ->
  branch:(branching -> (Projects.Ownership.made, string) result Lwt.t) ->
  unbranch:(unbranching -> (string, string) result Lwt.t) ->
  groom:(grooming -> (string, string) result) ->
  review:(reviewing -> (reviewed, string) result Lwt.t) ->
  switch:(switching -> (switched, string) result Lwt.t) ->
  hire:(crew -> (hired * hired list, string) result Lwt.t) ->
  unit

val start :
  t -> where:where -> context:Assist.Context.resolved list -> by:Protocol.steerer option -> string -> (Protocol.goal_id, Protocol.problem) result

(** A code search of any folder, with the index the agents keep for it, the staged changes read in place of its files. *)
val found : t -> root:string -> staged:Code.Search.staged list -> Code.Tool.asked -> Code.Search.t Lwt.t

(** The commands the turn of this question runs now, the latest begun last. *)
val look : t -> Protocol.question_id -> Protocol.live_command list Lwt.t

(** Ends one of them alone, by its key, and tells the runtime; the turn goes on. *)
val skip : t -> Protocol.question_id -> command:string -> (unit, Protocol.problem) result Lwt.t

val summon : t -> by:Protocol.steerer option -> string -> (Protocol.goal_id, Protocol.problem) result option
val steer_question : t -> Protocol.conversation_id -> (string -> (unit, string) result Lwt.t) option
val keep_preview : t -> question:Protocol.question_id -> Protocol.widget_revision -> (unit, Protocol.problem) result Lwt.t
val stop_question : t -> Protocol.question_id -> (unit, Protocol.problem) result

(** Stops the turns running in a deleted chat's room, and any that would start in it. *)
val close_room : t -> Protocol.conversation_id -> unit
val ask :
  t ->
  where:where ->
  thread:thread option ->
  recalled:string ->
  context:Assist.Context.resolved list ->
  ?action:Protocol.provider_action ->
  string ->
  (Protocol.question_id * (answered, Protocol.question_fault) result Lwt.t, Protocol.problem) result

(** Where a room agent's model thinks: on this machine, or on its owner's device, reached over a room link. *)
type thinker = Here of Model.t | Afar of afar

(** A brought agent's runtime on its owner's device: [think] runs one turn there on the room's briefing and the
    message it answers, while each MCP message the runtime sends comes back through {!answer}; [runs] answers for a
    command it would run in the lane. *)
and afar = { think : briefing:string -> string -> (string, string) result Lwt.t; runs : string -> Device.consent Lwt.t }

(** One turn of a room's agent in its lane: the lane's folder, where its model thinks, the room as the agent should
    know it, the words it answers, its [Room.*] calls, and what it does as it goes. *)
type lane = {
  folder : string;
  thinks : thinker;
  briefing : string;
  text : string;
  room : tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t;
  stepped : string -> unit;
  acted : Protocol.chat_action -> unit;
  chat : string;  (** The lane's key among the live runtime processes. *)
  asker : Protocol.capability_asker;  (** Who a capability card of this lane names: the room and its agent. *)
  next : Native_session.next;  (** How its turn meets a runtime that keeps sessions. *)
  settled : Native_session.place -> unit;  (** Where the turn left that session. *)
  steering : (string -> (unit, string) result Lwt.t) option -> unit;
      (** The running turn's way to take a message mid-turn ([turn/steer], Claude Code's stdin), and its end. *)
}

(** Runs the turn in the lane: natively in its live runtime process (Codex, Claude Code), writing through TeaIDE's
    [lane] tools, or as a teagent session; its answer, or why it gave none. *)
val lane : t -> lane -> (string, string) result Lwt.t

(** One seat of a groom: where it reads, the key of its own live session, its model, and how its turn meets that session. *)
type thinking = {
  where : where;
  context : Assist.Context.resolved list;
  seat : string;
  model : Model.t;
  next : Native_session.next;
  settled : Native_session.place -> unit;
  stepped : string -> unit;  (** What it reads now. *)
}

type thought = { said : (string, Protocol.question_fault) result Lwt.t; stop : unit -> unit }

(** One turn that can only read the project's files, in no chat's session and shown in none. *)
val think : t -> thinking -> string -> thought

(** The answer of a lane's MCP server to one JSON-RPC message of its runtime, by the lane's key ([lane.chat]): its
    [lane], [room], [capabilities] and browser tools, each call performed by the lane's running turn, and refused between turns. *)
val answer : t -> chat:string -> Json_rpc.t -> Json_rpc.t option Lwt.t

(** Where a goal stands as the log tells it, and whether it can go on with a larger budget. *)
module Course : sig
  (** An agent of the goal that may go on: what it was given, its steps, the files it read and changed, and the notes on
      its returned diffs. *)
  type stopped = {
    agent : Protocol.agent_id;
    title : string;
    task : string;
    steps : string list;
    read : string list;
    changed : string list;
    notes : string list;
  }

  (** One part of the plan: planned but never begun, stopped by the budget, or done with. *)
  type part = Unstarted of Plan.Task.t | Resumable of stopped | Settled of Protocol.agent_id

  (** What the planner left: no plan yet (the planner to resume, if it ran), or its parts. *)
  type plan = Unplanned of stopped option | Planned of { planner : Protocol.agent_id; parts : part list }

  (** A goal its budget stopped: its words, the budget and the tokens spent, the diffs merged and its plan. *)
  type spent = { goal : Protocol.goal_id; text : string; budget : int; spent : int; merged : int; plan : plan }

  type t =
    | Unknown
    | Starting  (** Written down, not launched yet. *)
    | Running of { budget : int; spent : int }
    | Spent of spent
    | Ended of Protocol.goal_ending  (** Ended some other way. *)

  (** A spent goal and the budget it goes on with, above what it spent. *)
  type raised = private { from : spent; budget : int }

  type refusal = Not_found | Still_running | Not_spent | Below_spent of { spent : int; asked : int }

  val of_events : Protocol.goal_id -> Protocol.event list -> t
  val raised : t -> budget:int -> (raised, refusal) result
end

val continue_goal : t -> by:string -> Protocol.goal_id -> budget:int -> (unit, Protocol.problem) result

(** Where words said to a running goal went: straight in, or into the wheel's queue at this place, from 1. *)
type entry = Went_in | Queued of int

(** What a message to a session did: a follow-up turn began, a setting changed, or a setting that widens what runs
    without asking waits for the person's yes. *)
type sent =
  | Followed of { goal : Protocol.goal_id; turn : int }
  | Interjected of { goal : Protocol.goal_id; interjection : Protocol.interjection_id; entry : entry }
      (** The goal runs, so the words went to its wheel (docs/collaboration.md, a shared wheel). *)
  | Started of { goal : Protocol.goal_id }  (** Its words summon a panel: a goal of its own arranges it, as from the start prompt. *)
  | Changed of { goal : Protocol.goal_id; setting : Protocol.session_setting }
  | Asked of { goal : Protocol.goal_id; decision : Protocol.decision_id }
  | Elsewhere of { goal : Protocol.goal_id }  (** Its words ask for another kind of work than the session's: nothing began. *)

(** Whom a message goes to: a goal's session, or one of its agents. *)
type addressee = Goal of Protocol.goal_id | Agent of Protocol.agent_id

(** What a message that asks for another kind of work than its session's does: offer a new chat first, or stay. *)
type mixed = Offer_new | Keep_here

val send :
  t ->
  by:string ->
  author:Protocol.steerer option ->
  context:Assist.Context.resolved list ->
  to_:addressee ->
  mixed:mixed ->
  string ->
  (sent, Protocol.problem) result

val take_wheel : t -> Protocol.goal_id -> by:Protocol.steerer -> (unit, Protocol.problem) result

val hand_wheel : t -> Protocol.goal_id -> by:Protocol.steerer -> Protocol.steerer -> (unit, Protocol.problem) result
val let_in : t -> by:Protocol.steerer -> Protocol.interjection_id -> (unit, Protocol.problem) result
val instruct : t -> by:Protocol.steerer -> Protocol.comment_id -> (sent, Protocol.problem) result
val hand_off : t -> context:Assist.Context.resolved list -> Protocol.agent_id -> model:string option -> string -> (sent, Protocol.problem) result
val rewind : t -> Protocol.goal_id -> (int, Protocol.problem) result Lwt.t
val set : t -> by:string -> Protocol.goal_id -> Protocol.session_setting -> (sent, Protocol.problem) result
val undo_setting : t -> by:string -> Protocol.goal_id -> (Protocol.session_setting, Protocol.problem) result
val session : t -> Protocol.goal_id -> (Yojson.Safe.t, Protocol.problem) result
val mark : t -> Protocol.session_ref -> Protocol.session_pin -> unit
val unarrange : t -> Protocol.goal_id -> (unit, Protocol.problem) result Lwt.t
val stop_goal : t -> Protocol.goal_id -> (unit, Protocol.problem) result
val stop_agent : t -> Protocol.agent_id -> (unit, Protocol.problem) result
val retry_agent : t -> Protocol.agent_id -> (unit, Protocol.problem) result
