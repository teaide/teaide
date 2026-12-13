(** What a device of the account is, recorded when it enrols: a core enrolling itself is a computer, a phone pairing or
    signing in through the PWA is a phone. *)

type t = Phone | Computer

val to_string : t -> string
val of_string : string -> t option
val to_json : t -> Yojson.Safe.t

(** The kind under this field, if the message records one: a device enrolled before kinds were recorded has none. *)
val of_json : string -> Yojson.Safe.t -> (t option, [> `Cloud_wire of Decode.error ]) result
