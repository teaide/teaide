(** A ULID: 48 bits of milliseconds since the epoch, then 80 random bits, as 26 characters of Crockford's base32.
    Two machines never mint the same one, and the text sorts by time. *)

type t

type refusal =
  | Wrong_length of int
  | Not_base32 of char
  | Overflow  (** A first character above 7: more than 128 bits. *)

val make : time:int -> entropy:string -> t
val fresh : time:int -> t
val of_string : string -> (t, [> `Ulid of refusal ]) result
val to_string : t -> string
val time : t -> int
val compare : t -> t -> int
val to_json : t -> Yojson.Basic.t
val of_json : Yojson.Basic.t -> t
val t_jsonschema : Yojson.Basic.t
