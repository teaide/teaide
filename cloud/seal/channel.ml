type error = Bad_point | Forged | Exhausted
type role = Opener | Answerer

module Hello = struct
  type t = string

  let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
  let to_octets t = t
end

module Derive = Hkdf.Make (Digestif.SHA256)

module Proof = struct
  (** A code still to stretch over the stream's transcript, or octets ready to mix in. *)
  type t = Stretched of string | Held of string

  let rounds = 1_000_000
  let pairing code = Stretched code
  let asking = Held Digestif.SHA256.(to_raw_string (digest_string "teaide phone v0 asking"))
  let key credential = Derive.expand ~prk:(Derive.extract ~salt:"" credential) ~info:"teaide phone v0 paired" 32
  let kept key = match String.length key with 32 -> Some (Held key) | _ -> None
  let invited invite = Held (Invited.proof invite)

  let octets t transcript =
    match t with
    | Held octets -> octets
    | Stretched code -> Pbkdf.pbkdf2 ~prf:`SHA256 ~password:code ~salt:("teaide phone v0 pairing\n" ^ transcript) ~count:rounds ~dk_len:32l
end

type pending = { secret : Mirage_crypto_ec.X25519.secret; hello : Hello.t }
type t = { outgoing : Mirage_crypto.Chacha20.key; incoming : Mirage_crypto.Chacha20.key; sent : int64; received : int64 }

let start () =
  let secret, hello = Mirage_crypto_ec.X25519.gen_key ~g:(Entropy.generator ()) () in
  ({ secret; hello }, hello)

let known octets = Result.to_option (Result.map (fun (secret, hello) -> ({ secret; hello }, hello)) (Mirage_crypto_ec.X25519.secret_of_octets octets))

let derived keys pending role ~peer ~salt ~info ~proof hello =
  match (Mirage_crypto_ec.X25519.key_exchange pending.secret hello, Keys.agree keys peer) with
  | Ok fresh, Some lasting ->
      let mine = Cloud_wire.Public_key.Box.to_octets (Keys.box_key keys) and theirs = Cloud_wire.Public_key.Box.to_octets peer in
      let transcript = match role with Opener -> [ pending.hello; hello; mine; theirs ] | Answerer -> [ hello; pending.hello; theirs; mine ] in
      let okm = Derive.expand ~prk:(Derive.extract ~salt (fresh ^ lasting ^ proof (String.concat "" transcript))) ~info:(String.concat "" (info :: transcript)) 64 in
      let forward = Mirage_crypto.Chacha20.of_secret (String.sub okm 0 32) and backward = Mirage_crypto.Chacha20.of_secret (String.sub okm 32 32) in
      let outgoing, incoming = match role with Opener -> (forward, backward) | Answerer -> (backward, forward) in
      Ok { outgoing; incoming; sent = 0L; received = 0L }
  | Error _, _ | _, None -> Error (`Seal Bad_point)

let agree keys pending role ~peer hello = derived keys pending role ~peer ~salt:"teaide cloud v0 channel" ~info:"teaide cloud v0 keys" ~proof:(fun _ -> "") hello

let vouched keys pending role ~peer ~proof hello =
  derived keys pending role ~peer ~salt:"teaide phone v0 channel" ~info:"teaide phone v0 keys" ~proof:(Proof.octets proof) hello

let shared pending role ~secret hello =
  match Mirage_crypto_ec.X25519.key_exchange pending.secret hello with
  | Ok fresh ->
      let transcript = match role with Opener -> [ pending.hello; hello ] | Answerer -> [ hello; pending.hello ] in
      let okm =
        Derive.expand ~prk:(Derive.extract ~salt:"teaide room link v0" (fresh ^ secret)) ~info:(String.concat "" ("teaide room link v0 keys" :: transcript)) 64
      in
      let forward = Mirage_crypto.Chacha20.of_secret (String.sub okm 0 32) and backward = Mirage_crypto.Chacha20.of_secret (String.sub okm 32 32) in
      let outgoing, incoming = match role with Opener -> (forward, backward) | Answerer -> (backward, forward) in
      Ok { outgoing; incoming; sent = 0L; received = 0L }
  | Error _ -> Error (`Seal Bad_point)

let nonce counter =
  let bytes = Bytes.make 12 '\000' in
  Bytes.set_int64_be bytes 4 counter;
  Bytes.to_string bytes

let seal t plain =
  match t.sent with
  | sent when sent = Int64.max_int -> Error (`Seal Exhausted)
  | sent -> Ok ({ t with sent = Int64.succ sent }, Mirage_crypto.Chacha20.authenticate_encrypt ~key:t.outgoing ~nonce:(nonce sent) plain)

let unseal t sealed =
  match t.received with
  | received when received = Int64.max_int -> Error (`Seal Exhausted)
  | received ->
      Option.fold ~none:(Error (`Seal Forged))
        ~some:(fun plain -> Ok ({ t with received = Int64.succ received }, plain))
        (match String.length sealed >= Mirage_crypto.Chacha20.tag_size with
        | true -> Mirage_crypto.Chacha20.authenticate_decrypt ~key:t.incoming ~nonce:(nonce received) sealed
        | false -> None)
