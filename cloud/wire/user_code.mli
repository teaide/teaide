(** The short code a person checks on two screens, TeaIDE's sheet and the cloud's sign-in page: 8 symbols of Crockford's
    base32 (no I, L, O or U), shown as [XXXX-XXXX]. Read back in either case, with or without the dash, I and L as 1, O
    as 0. *)

type t

val fresh : (int -> string) -> t
val of_string : string -> t option
val to_string : t -> string
val equal : t -> t -> bool
