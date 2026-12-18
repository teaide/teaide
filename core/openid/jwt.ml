open Jsonkit.Primitives

type t = { algorithm : string; claims : Yojson.Safe.t; signed : string; signature : string }
type error = Malformed | Bad_signature
type header = { alg : string option; [@option] kid : string option [@option] [@drop_default] } [@@deriving json]

let unpadded text = Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text)
let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets

let decode token =
  let parsed text =
    Option.bind (unpadded text) (fun json ->
        match Yojson.Safe.from_string json with
        | object_ -> Option.map (fun _ -> object_) (Derived.Object.fields object_)
        | exception Yojson.Json_error _ -> None)
  in
  match String.split_on_char '.' token with
  | [ header; payload; signature ] -> (
      match (Option.bind (parsed header) (fun json -> Result.to_option (Derived.read header_of_json json)), parsed payload, unpadded signature) with
      | Some { alg; _ }, Some claims, Some signature -> Ok { algorithm = Option.value ~default:"" alg; claims; signed = header ^ "." ^ payload; signature }
      | _ -> Error (`Jwt Malformed))
  | _ -> Error (`Jwt Malformed)

let algorithm t = t.algorithm
let claims t = t.claims
let mac ~secret text = Digestif.SHA256.(to_raw_string (hmac_string ~key:secret text))

let hs256_verified ~secret t =
  match Eqaf.equal t.signature (mac ~secret t.signed) with true -> Ok t | false -> Error (`Jwt Bad_signature)

let es256_verified key t =
  match String.length t.signature with
  | 64 -> (
      match
        Mirage_crypto_ec.P256.Dsa.verify ~key (String.sub t.signature 0 32, String.sub t.signature 32 32) (Digestif.SHA256.(to_raw_string (digest_string t.signed)))
      with
      | true -> Ok t
      | false -> Error (`Jwt Bad_signature))
  | _ -> Error (`Jwt Bad_signature)

let compact header claims sign =
  let signed = encoded (Yojson.Basic.to_string (header_to_json header)) ^ "." ^ encoded (Yojson.Safe.to_string claims) in
  signed ^ "." ^ encoded (sign signed)

let hs256 ~secret claims = compact { alg = Some "HS256"; kid = None } claims (mac ~secret)

let es256 key ~kid claims =
  compact { alg = Some "ES256"; kid = Some kid } claims (fun signed ->
      let r, s = Mirage_crypto_ec.P256.Dsa.sign ~mask:`No ~key (Digestif.SHA256.(to_raw_string (digest_string signed))) in
      r ^ s)
