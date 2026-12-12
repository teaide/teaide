(** How long a widget may cover the screen: 1 to {!most} seconds. *)
type t

val most : int
val of_int : int -> t option
val to_int : t -> int
