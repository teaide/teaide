(** Whether a core that owes an answer is still there: it is given up only after it missed two looks in a row. *)

type t

type look =
  | Nothing_awaited  (** No call waits, so it was not asked. *)
  | There  (** It said how it stands. *)
  | Mute  (** It did not say in time. *)

type verdict =
  | Wait  (** Look again later. *)
  | Look_again  (** Look again at once. *)
  | Give_up

val fresh : t
val step : t -> look -> t * verdict
