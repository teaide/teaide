(** A claim's version in a room's plan: every change of a claim takes the next one, so a later claim always has a
    greater lease and a stale one is told apart by its number alone. *)

type t = private int

val first : t
val next : t -> t

(** A lease read from the wire: a positive number. *)
val of_int : int -> t option
