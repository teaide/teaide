(** For each client, the clocks below which every struct is in the relay's log, with no gap. *)

type t

val empty : t
val cover : t -> Update.t -> t
val encode : t -> string
