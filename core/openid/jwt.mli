(** A JSON Web Token in its compact form, [header.payload.signature], each part unpadded base64url. *)

type t

type error =
  | Malformed  (** Not three parts of base64url, or a part that is not a JSON object. *)
  | Bad_signature

val decode : string -> (t, [> `Jwt of error ]) result

val algorithm : t -> string

val claims : t -> Yojson.Safe.t

val hs256_verified : secret:string -> t -> (t, [> `Jwt of error ]) result

val es256_verified : Mirage_crypto_ec.P256.Dsa.pub -> t -> (t, [> `Jwt of error ]) result

val hs256 : secret:string -> Yojson.Safe.t -> string

val es256 : Mirage_crypto_ec.P256.Dsa.priv -> kid:string -> Yojson.Safe.t -> string
