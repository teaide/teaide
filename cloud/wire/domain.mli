(** An internet domain as an email address ends with it: lower case, at least two labels. *)

type t

val of_string : string -> t option
val to_string : t -> string
val equal : t -> t -> bool
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
