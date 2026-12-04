(** What the widget maker, the critic, the planner and the agents need from the host: the model behind teagent's model
    server, metered against a job (R-T166, K2), and a folder made before it is granted (R-T168). Nothing here writes a
    widget or reaches the project. *)

(** The model behind teagent's model server: each turn is held against one job's tokens before it starts, cut to what
    the job has left, ended when the job ends, journaled in the job, and charged what it used. *)
module Meter : sig
  type t

  val metered : Model.t -> Job.t -> charged:(Llm.usage -> unit) -> t
  val unmetered : project:string -> Model.t -> t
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
