(** A one-time pairing code: 8 symbols of Crockford's base32 (40 random bits), shown as [XXXX-XXXX]. *)

type t

type refusal = Malformed  (** Not 8 Crockford base32 symbols once spaces and dashes are dropped. *)

val mint : (int -> string) -> t
val parse : string -> (t, [> `Pairing_code of refusal ]) result
val to_string : t -> string
val same : t -> t -> t option
