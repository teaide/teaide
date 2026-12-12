(** A device's own keys: Ed25519 to sign its challenges, X25519 to agree end-to-end keys with its peers. The secrets stay on the device. *)

type t

val generate : unit -> t
val sign_key : t -> Cloud_wire.Public_key.Sign.t
val box_key : t -> Cloud_wire.Public_key.Box.t
val sign : t -> string -> string
val verified : Cloud_wire.Public_key.Sign.t -> signature:string -> string -> string option
val agree : t -> Cloud_wire.Public_key.Box.t -> string option
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Cloud_wire.Decode.error ]) result
