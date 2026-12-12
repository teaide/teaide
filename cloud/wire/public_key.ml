module type S = sig
  type t

  val of_octets : string -> t option
  val to_octets : t -> string
  val to_json : t -> Yojson.Safe.t
  val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end

module Make (K : sig
  val what : string
end) =
struct
  type t = string

  let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
  let to_octets t = t
  let to_json t = Decode.encoded t
  let of_json name json = Decode.parsed name ~expected:K.what of_octets (Decode.octets name json)
end

module Sign = Make (struct
  let what = "a 32-octet Ed25519 public key"
end)

module Box = Make (struct
  let what = "a 32-octet X25519 public key"
end)
