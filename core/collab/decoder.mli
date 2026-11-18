(** A cursor over lib0-encoded bytes; a malformed value stops the whole run. *)

type t

type error =
  | Truncated  (** The bytes ended inside a value. *)
  | Oversized  (** A number, length or nesting beyond what the relay accepts. *)
  | Unknown_tag of int  (** A type tag the format does not define. *)
  | Leftover of int  (** Bytes left after the last value. *)

val run : string -> (t -> 'a) -> ('a, [> `Decoder of error ]) result
val uint8 : t -> int
val varuint : t -> int
val var_bytes : t -> string
val any : t -> unit
val unknown : int -> 'a
