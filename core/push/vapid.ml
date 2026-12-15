open Jsonkit.Primitives

type t = { key : Mirage_crypto_ec.P256.Dsa.priv; point : string }
type refusal = Not_a_key

let of_key key = { key; point = Mirage_crypto_ec.P256.Dsa.(pub_to_octets (pub_of_priv key)) }
let generate () =
  of_key (fst (Mirage_crypto_ec.P256.Dsa.generate ~g:(Mirage_crypto_rng.create (module Mirage_crypto_rng_unix.Getentropy)) ()))

let of_octets octets =
  Result.fold
    ~ok:(fun key -> Ok (of_key key))
    ~error:(fun _ -> Error (`Vapid Not_a_key))
    (Mirage_crypto_ec.P256.Dsa.priv_of_octets octets)

let to_octets t = Mirage_crypto_ec.P256.Dsa.priv_to_octets t.key
let public_key t = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet t.point

type header = { typ : string; alg : string } [@@deriving to_json]
type claims = { aud : string; exp : int; sub : string } [@@deriving to_json]

let authorization t ~audience ~subject ~expires =
  let segment json = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (Yojson.Basic.to_string json) in
  let signed =
    segment (header_to_json { typ = "JWT"; alg = "ES256" })
    ^ "."
    ^ segment (claims_to_json { aud = audience; exp = Float.to_int expires; sub = subject })
  in
  let r, s =
    Mirage_crypto_ec.P256.Dsa.sign
      ~mask:(`Yes_with (Mirage_crypto_rng.create (module Mirage_crypto_rng_unix.Getentropy)))
      ~key:t.key
      Digestif.SHA256.(to_raw_string (digest_string signed))
  in
  Printf.sprintf "vapid t=%s.%s, k=%s" signed (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (r ^ s)) (public_key t)
