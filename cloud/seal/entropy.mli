(** Random octets from the system's entropy source. *)

val generator : unit -> Mirage_crypto_rng.g
val octets : int -> string
