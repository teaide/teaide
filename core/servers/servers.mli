(** What the widget maker, the critic, the planner, the agents and questions need from the host: the model behind
    teagent's model server, metered against a job (R-T166, K2), where a job journals its turns, and a folder made before
    it is granted (R-T168). Nothing here writes a widget or reaches the project's files. *)

(** Where a job journals its host turns: [.teaide/log/goals], [questions] or [reviews] of the project, as
    [<key>.jsonl]; or, when TEAIDE_REPLAY_GOALS names a folder, that folder's [<key>.jsonl], replayed. [recorded] reads
    the events of such a file, or of an agent's, none when it cannot be read. *)
module Journal : sig
  (** What the job works on, which names its journal. *)
  type t = Goal of Protocol.goal_id | Question of Protocol.question_id | Review of Protocol.shot_id

  val opened : project:string -> t -> Job.Journal.t
  val recorded : string -> Driver.event list
end

(** The model behind teagent's model server: each turn is held against one job's tokens before it starts, cut to what
    the job has left, ended when the job ends, journaled in the job, and charged what it used. [quota] bounds a job's tokens
    and nothing else; [bounded] meters against a root job of its own over the project with such a quota. *)
module Meter : sig
  type t

  val quota : tokens:int -> Job.Quota.t
  val metered : Model.t -> Job.t -> charged:(Llm.usage -> unit) -> t
  val bounded : project:string -> journal:Job.Journal.t -> tokens:int -> Model.t -> t
  val named : t -> string -> t

  val turn :
    t ->
    cue:Model.cue ->
    ?stable:string ->
    system:string ->
    Llm.message list ->
    (Llm.reply, [> `Model of Protocol.model_fault | `Killed of string ]) result Lwt.t
end

(** A model turn the host makes itself and hands to the session that asked for it. *)
module Turn : sig
  (** One message of a conversation with the model. *)
  type said

  val person : string -> said
  val model : string -> said

  (** The tokens one or more turns took. *)
  type usage

  val none : usage
  val plus : usage -> usage -> usage

  (** What the model answered, and what the turn took. *)
  type reply = { text : string; usage : usage }

  val asked :
    Meter.t ->
    cue:Model.cue ->
    ?stable:string ->
    system:string ->
    said list ->
    (reply, [> `Model of Protocol.model_fault | `Killed of string ]) result Lwt.t

  (** A reply as a teagent session takes it from its author, its tokens counted on the session. *)
  val authored : reply -> Llm.reply
end

(** A folder a teagent OS is granted at: teagent grants only a folder that exists, so the host makes it first. *)
module Root : sig
  (** The OS of one folder: write and read inside it, nothing else, no network. *)
  val granted : string -> (Os.t, [> `Root of string ]) result
end
