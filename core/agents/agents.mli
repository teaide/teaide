(** Goals that real teagent agents work on. The first program of a goal is a planner that splits
    it into parts; an agent per part works in a git worktree of its own and merges what the
    person accepts into the goal's branch. Questions, diffs, consent and merge conflicts wait for
    the person in the log, and tokens count against the goal's budget. *)

type t

val create :
  Log.t -> session:Protocol.session_id -> project:string -> hub:Integration.Hub.t -> skills:Skills.Catalog.roots -> studio:Studio.t -> t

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
val stop_goal : t -> Protocol.goal_id -> (unit, Protocol.problem) result
val stop_agent : t -> Protocol.agent_id -> (unit, Protocol.problem) result
