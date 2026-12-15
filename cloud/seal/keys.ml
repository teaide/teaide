type t = { signing : Mirage_crypto_ec.Ed25519.priv; boxing : Mirage_crypto_ec.X25519.secret; box : string }

let generate () =
  let signing, _ = Mirage_crypto_ec.Ed25519.generate ~g:(Entropy.generator ()) () in
  let boxing, box = Mirage_crypto_ec.X25519.gen_key ~g:(Entropy.generator ()) () in
  { signing; boxing; box }

let sign_key t = Option.get (Cloud_wire.Public_key.Sign.of_octets (Mirage_crypto_ec.Ed25519.pub_to_octets (Mirage_crypto_ec.Ed25519.pub_of_priv t.signing)))
let box_key t = Option.get (Cloud_wire.Public_key.Box.of_octets t.box)
let sign t message = Mirage_crypto_ec.Ed25519.sign ~key:t.signing message

let verified key ~signature message =
  Option.bind (Result.to_option (Mirage_crypto_ec.Ed25519.pub_of_octets (Cloud_wire.Public_key.Sign.to_octets key))) (fun key ->
      match Mirage_crypto_ec.Ed25519.verify ~key signature ~msg:message with true -> Some message | false -> None)

let agree t peer = Result.to_option (Mirage_crypto_ec.X25519.key_exchange t.boxing (Cloud_wire.Public_key.Box.to_octets peer))

type wire = { sign_secret : Derived.Foreign.t; box_secret : Derived.Foreign.t } [@@deriving to_json]

let to_json t =
  (wire_to_json
     {
       sign_secret = Derived.Foreign.taken (Cloud_wire.Decode.encoded (Mirage_crypto_ec.Ed25519.priv_to_octets t.signing));
       box_secret = Derived.Foreign.taken (Cloud_wire.Decode.encoded (Mirage_crypto_ec.X25519.secret_to_octets t.boxing));
     }
   :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let* signing =
    Cloud_wire.Decode.parsed "sign_secret" ~expected:"an Ed25519 secret key"
      (fun octets -> Result.to_option (Mirage_crypto_ec.Ed25519.priv_of_octets octets))
      (Cloud_wire.Decode.octets "sign_secret" json)
  in
  let* boxing, box =
    Cloud_wire.Decode.parsed "box_secret" ~expected:"an X25519 secret key"
      (fun octets -> Result.to_option (Mirage_crypto_ec.X25519.secret_of_octets octets))
      (Cloud_wire.Decode.octets "box_secret" json)
  in
  Ok { signing; boxing; box }
