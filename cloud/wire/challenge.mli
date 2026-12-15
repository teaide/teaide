(** A one-time value a device signs to open a session: it never sends a secret, only a signature. *)

type t

(** A device asks for a challenge. *)
type request = { device : Device.Id.t }

val fresh : (int -> string) -> t
val octets : t -> string
val of_octets : string -> t option
val statement : device:Device.Id.t -> t -> string
val to_json : t -> Yojson.Safe.t
val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
val request_to_json : request -> Yojson.Safe.t
val request_of_json : Yojson.Safe.t -> (request, [> `Cloud_wire of Decode.error ]) result

val issued_to_json : t -> Yojson.Safe.t
val issued_of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
