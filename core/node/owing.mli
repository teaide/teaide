(** The answers a connection still owes the one who asked over it, and when it may close. *)

type t

type event =
  | Asked  (** A request came. *)
  | Answered  (** One answer went out. *)
  | Hung_up  (** The other side will send no more; it may still read. *)

type verdict = Keep | Close  (** Said once, when the other side has hung up and nothing is owed. *)

val fresh : t
val step : t -> event -> t * verdict
