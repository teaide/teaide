(** Who may join: the owner by the launch token, invited guests by theirs; tokens live only in memory. *)

type t

val create : Log.t -> session:Protocol.session_id -> owner:Person.Name.t -> t
val own : t -> string -> unit
val holder : t -> string -> Person.t option
val owner : t -> Person.t
val invite : t -> Person.Name.t -> Person.t * string
val enlist : t -> Person.t -> unit
val welcome : t -> Person.Name.t -> Person.t
