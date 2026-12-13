(** A positive number of tokens: a cap, a person's spend a day. *)

type t = private int

val of_int : int -> t option
val smaller : t -> t -> t
