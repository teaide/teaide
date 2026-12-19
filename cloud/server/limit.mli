(** A token bucket: the relay spends an account's octets from one, an endpoint anyone may call a client's calls. *)

(** Tokens a second, and the most it holds at once. *)
type budget = { rate : float; burst : float }

type t

(** What taking from the bucket gave. *)
type outcome = Taken of t | Short of { retry_after : Duration.t }

val every : Duration.t -> burst:int -> budget
val full : budget -> now:float -> t
val take : budget -> t -> now:float -> cost:float -> outcome
val drawn : budget -> t -> now:float -> t option
