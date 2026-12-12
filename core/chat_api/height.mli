(** How tall a preview card is in a thread: 1 to {!most} CSS pixels. *)
type t

val most : int
val of_int : int -> t option
val to_int : t -> int
