(** The public half of a device's key: 32 octets, sent as unpadded base64url. *)

module type S = sig
  type t

  val of_octets : string -> t option
  val to_octets : t -> string
  val to_json : t -> Yojson.Safe.t
  val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end

(** An Ed25519 key that signs the device's challenges. *)
module Sign : S

(** An X25519 key that the device's peers agree end-to-end keys with. *)
module Box : S
