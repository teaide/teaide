(** lib0 encoding into a growing buffer. *)

type t

val create : unit -> t
val uint8 : t -> int -> unit
val varuint : t -> int -> unit
val var_bytes : t -> string -> unit
val contents : t -> string
