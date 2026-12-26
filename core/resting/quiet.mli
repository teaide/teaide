(** How long a core has been idle, counted in looks at it rather than by the clock: a machine that slept has not been
    idle all that time. Pure. *)

type t
type verdict = Keep | Rest

val fresh : t
val looks : int
val step : t -> Standing.t -> t * verdict
