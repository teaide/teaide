(** Proof Key for Code Exchange (RFC 7636) with S256. *)

type t

val fresh : (int -> string) -> t

val challenge : t -> string

val verifier : t -> string

val answers : challenge:string -> string -> t option
