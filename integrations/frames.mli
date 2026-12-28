(** Messages framed with Content-Length headers, as language servers and debug adapters send them, read from pieces of any size. *)

type t

val create : unit -> t

(** The bodies whole once these bytes came, in order. What else a server prints between frames is passed over. *)
val feed : t -> string -> string list
