(** A token bucket per account: what the relay may carry for it, and when it may go on. *)

(** Octets a second, and the most it may send at once. *)
type budget = { rate : float; burst : float }

type t

(** What taking from the bucket gave. *)
type outcome = Taken of t | Short of { retry_after : float }

val full : budget -> now:float -> t
val take : budget -> t -> now:float -> cost:float -> outcome
