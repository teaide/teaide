(** Goals that real teagent agents work on. The first program of a goal is a planner that splits
    it into parts; an agent per part works in a git worktree of its own and merges what the
    person accepts into the goal's branch. Questions, diffs, consent and merge conflicts wait for
    the person in the log, and tokens count against the goal's budget. *)

type t

val create :
  Log.t ->
  session:Protocol.session_id ->
  project:string ->
  hub:Integration.Hub.t ->
  skills:Skills.Catalog.roots ->
  studio:Studio.t ->
  person:string ->
  t

(** The thread a question belongs to, and the turn that asks it. *)
type thread = { conversation : Protocol.conversation_id; turn : string }

(** What a question found: the answer in Markdown, the files it rests on, the tokens it took and the model that wrote it. *)
type answered = { answer : string; sources : Protocol.citation list; tokens : int; model : string }

val answering : Integration.Hub.t -> apis:Api.t list -> asked:(string -> Device.consent Lwt.t) -> string -> Device.consent Lwt.t

val start : t -> context:Assist.Context.resolved list -> string -> (Protocol.goal_id, Protocol.problem) result
val ask :
  t ->
  thread:thread option ->
  recalled:string ->
  context:Assist.Context.resolved list ->
  string ->
  (Protocol.question_id * (answered, Protocol.question_fault) result Lwt.t, Protocol.problem) result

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

val stop_goal : t -> Protocol.goal_id -> (unit, Protocol.problem) result
val stop_agent : t -> Protocol.agent_id -> (unit, Protocol.problem) result
