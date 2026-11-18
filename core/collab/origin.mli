(** A browser origin besides the local one that may reach the core: an HTTPS tunnel the owner opted into. *)

type t

type refusal =
  | Not_https  (** Anything but [https://] would carry the token in clear text. *)
  | Not_bare  (** A path, query, fragment or user name after the host. *)
  | No_host

val parse : string -> (t, [> `Origin of refusal ]) result
val matches : t -> string -> t option
val to_string : t -> string
