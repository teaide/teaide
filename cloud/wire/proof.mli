(** A device's signature over its challenge, and the session it earns. *)

type t = { device : Device.Id.t; challenge : Challenge.t; signature : string  (** 64 octets of Ed25519. *) }

type answer = { session : Session.device Session.t; expires : float }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
val answer_to_json : answer -> Yojson.Safe.t
val answer_of_json : Yojson.Safe.t -> (answer, [> `Cloud_wire of Decode.error ]) result
