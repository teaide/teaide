(** Everyone who may join: the owner with the core's launch token, and the guests the owner invited.
    People are logged as [person.invited] the first time they matter; tokens live only in memory. *)

type t

val create : Log.t -> session:Protocol.session_id -> owner:Person.Name.t -> t
val own : t -> string -> unit
val holder : t -> string -> Person.t option
val invite : t -> Person.Name.t -> Person.t * string
val enlist : t -> Person.t -> unit
