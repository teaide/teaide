(** A name a person gives: 1 to 64 bytes of UTF-8 with no control characters, trimmed. *)

type t

val of_string : string -> t option
val to_string : t -> string
val equal : t -> t -> bool
val to_json : t -> Yojson.Safe.t
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
