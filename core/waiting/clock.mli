(** Instants as integrations write them, in UTC or with their offset from it, and how long ago one was, as the tile says it. *)

type t = private float

val of_rfc3339 : string -> t option
val of_seconds : float -> t
val to_rfc3339 : t -> string

val now : unit -> t
val age : now:t -> t -> string
