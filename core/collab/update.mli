(** A Yjs v1 document update: bytes the relay keeps and forwards without merging. *)

type t

(** What arrived where an update was expected. *)
type incoming =
  | Nothing  (** The empty update: no structs and no deletions. *)
  | Changes of t

(** The clocks [first] up to [after] of one client that an update's structs cover. *)
type run = { client : int; first : int; after : int }

val of_wire : string -> incoming
val to_string : t -> string
val runs : t -> (run list, [> `Decoder of Decoder.error ]) result
val seed : client:int -> root:string -> string -> incoming
