(** A work email address: one [@], a local part, and a lower-case domain with a dot. *)

type t

val of_string : string -> t option
val to_string : t -> string
val domain : t -> Domain.t
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
