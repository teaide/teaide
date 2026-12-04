(** A shared document while someone has it open, speaking the y-websocket sync and awareness protocol. *)

type t
type peer

type refusal =
  | Stale  (** The file is no longer at the version the document is named after. *)
  | Unshareable  (** The file is binary or too large to share. *)

(** Whether anyone is left after a peer leaves. *)
type left = Occupied | Deserted

(** Someone whose client is in the room, with what their client last said they are doing ([here], or [null]). *)
type presence = { person : Person.t; here : Yojson.Safe.t }

val open_ : dir:string -> Doc.t -> (t, [> `Room of refusal | `Store of Store.error ]) result
val join : t -> Person.t -> Socket.t -> peer Lwt.t
val receive : t -> peer -> string -> unit Lwt.t
val leave : t -> peer -> left
val present_people : t -> presence list
val close : t -> unit
