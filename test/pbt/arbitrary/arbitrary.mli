(** Messages of the protocol built from its schema. *)

val value : Schema.ty -> Yojson.Safe.t QCheck2.Gen.t
val message : Schema.message list -> (string * Yojson.Safe.t) QCheck2.Gen.t
val payload : ids:(string -> string QCheck2.Gen.t) -> Schema.message -> Yojson.Safe.t QCheck2.Gen.t
val every : ids:(string -> string QCheck2.Gen.t) -> Schema.message list -> (string * Yojson.Safe.t) list QCheck2.Gen.t
val body : Protocol.body QCheck2.Gen.t

(** A value of this type, given in today's form, as it was written before: a variant as an object with its case in [tag]. *)
val tagged : Schema.ty -> Yojson.Safe.t -> Yojson.Safe.t

(** What happens in a project's chats, act by act as the log tells it, and which of it belongs to one chat. *)
module Act : sig
  type t =
    | Started of string
    | Spawned of { agent : string; goal : string; parent : string option }
    | Stepped of string
    | Ran of string
    | Touched of { agent : string; read : string list; changed : string list }
    | Staged of { diff : string; agent : string; files : string list }
    | Accepted of string
    | Asked of { decision : string; agent : string }
    | Answered of string
    | Consented of { consent : string; agent : string option }
    | Granted of string
    | Commented of { comment : string; file : string }
    | Replied of { comment : string; thread : string }
    | Questioned of { question : string; thread : string }
    | Settled of string
    | Followed of string
    | Desked of string  (** A widget goes live: the desktop she is shown in, or any other. *)
    | Made of { question : string; widget : string }  (** A question keeps the widget it made. *)
    | Ticked of { agent : string; model : string }  (** An agent's model turn is counted, naming its model. *)
    | Noise of Protocol.body

  val body : t -> Protocol.body
  val goals : string list
  val threads : string list
  val files : string list
  val models : string list

  (** The widgets every guest's desktop is. *)
  val desks : string list

  val id : string -> string QCheck2.Gen.t
  val gen : goals:string list -> threads:string list -> files:string list -> prefix:string -> t QCheck2.Gen.t
  val acts : t list QCheck2.Gen.t

  (** A chat a guest may be held to, by its room key. *)
  val key : string QCheck2.Gen.t

  (** The acts as the log's events, numbered from 0. *)
  val events : t list -> Protocol.event list

  (** What the model says of a chat after some acts: the ids that belong to it and the files it touched. *)
  type held = { ids : string list; touched : string list }

  (** The chat of this room key after the acts, and the events of [events] that belong to it. *)
  val held : string -> t list -> held * Protocol.event list
end
