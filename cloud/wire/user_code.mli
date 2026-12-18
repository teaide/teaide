(** The short code a person checks on TeaIDE's sheet and the sign-in page: [XXXX-XXXX] in Crockford's base32. *)

type t

val fresh : (int -> string) -> t
val of_string : string -> t option
val to_string : t -> string
val equal : t -> t -> bool
