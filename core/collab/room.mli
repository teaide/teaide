(** A shared document while someone has it open, speaking the y-websocket sync and awareness protocol. *)

type t
type peer

type refusal =
  | Stale  (** The file is no longer at the version the document is named after. *)
  | Unshareable  (** The file is binary or too large to share. *)

(** Whether anyone is left after a peer leaves. *)
type left = Occupied | Deserted

(** What a peer may do to the document: change it, or only read it. *)
type hand = Writes | Reads

(** What a peer sees of other people's presence: every state, or each state the lens lets through (the rest look gone). *)
type sight = Everyone | Through of (Yojson.Safe.t -> Yojson.Safe.t option)

(** Someone whose client is in the room, with what their client last said they are doing ([here], or [null]). *)
type presence = { person : Person.t; here : Yojson.Safe.t }

val open_ : dir:string -> Doc.t -> (t, [> `Room of refusal | `Store of Store.error ]) result
val join : t -> Person.t -> Socket.t -> hand -> sight -> peer Lwt.t
val receive : t -> peer -> string -> unit Lwt.t
val leave : t -> peer -> left
val present_people : t -> presence list

(** Who is typing now, and in which chat. *)
val typing : t -> (Person.t * string) list

(** Tells the room this person types in a chat now, or stopped; told to everyone here, lapsing as a client's would. *)
val typed : t -> Person.t -> string option -> unit

val close : t -> unit
