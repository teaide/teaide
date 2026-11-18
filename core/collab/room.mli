(** A shared document while someone has it open: its update log, the people on it and their awareness.
    Speaks the y-websocket protocol: sync step 1 and 2, updates, awareness and awareness queries. *)

type t
type peer

type refusal =
  | Stale  (** The file is no longer at the version the document is named after. *)
  | Unshareable  (** The file is binary or too large to share. *)

(** Whether anyone is left after a peer leaves. *)
type left = Occupied | Deserted

val text_root : string
val open_ : dir:string -> Doc.t -> (t, [> `Room of refusal | `Store of Store.error ]) result
val join : t -> Person.t -> Socket.t -> peer Lwt.t
val receive : t -> peer -> string -> unit Lwt.t
val leave : t -> peer -> left
val close : t -> unit
