(** What the widget maker, the critic and the widget blueprints still need from the host because teagent cannot do it
    yet: a model turn as a metered call (R-T166, R-T167) and a folder made before it is granted (R-T168). Nothing
    here writes a widget or reaches the project. *)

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

  val asked : Model.t -> cue:Model.cue -> ?stable:string -> system:string -> said list -> (reply, [> `Model of Protocol.model_fault ]) result Lwt.t

  (** A reply as a teagent session takes it from its author, its tokens counted on the session. *)
  val authored : reply -> Llm.reply
end

(** A folder a teagent OS is granted at: teagent grants only a folder that exists, so the host makes it first. *)
module Root : sig
  (** The OS of one folder: write and read inside it, nothing else, no network. *)
  val granted : string -> (Os.t, [> `Root of string ]) result
end
