(** A work email address as a person types it: one [@], a local part and a domain with a dot, at most 254 bytes. The
    domain is kept in lower case. *)

type t

val of_string : string -> t option
val to_string : t -> string

val domain : t -> string
