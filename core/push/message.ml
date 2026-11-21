type refusal = Too_long of int

let encrypt ?salt ?sender subscription plaintext =
  match String.length plaintext with
  | length when length > 4096 - 86 - 1 - 16 -> Error (`Message (Too_long length))
  | _ ->
      let g = Mirage_crypto_rng.create (module Mirage_crypto_rng_unix.Getentropy) in
      let salt =
        match Option.value salt ~default:(Mirage_crypto_rng.generate ~g 16) with
        | salt when String.length salt = 16 -> salt
        | _ -> invalid_arg "Push.Message.encrypt: the salt is not 16 bytes"
      in
      let secret, public =
        match sender with
        | None -> Mirage_crypto_ec.P256.Dh.gen_key ~g ()
        | Some octets ->
            Result.fold ~ok:Fun.id
              ~error:(fun _ -> invalid_arg "Push.Message.encrypt: the sender is not a P-256 private scalar")
              (Mirage_crypto_ec.P256.Dh.secret_of_octets octets)
      in
      let receiver = Subscription.key subscription in
      let shared =
        Result.fold ~ok:Fun.id
          ~error:(fun _ -> invalid_arg "Push.Message.encrypt: the subscription key is not on the curve")
          (Mirage_crypto_ec.P256.Dh.key_exchange secret receiver)
      in
      let hmac key data = Digestif.SHA256.(to_raw_string (hmac_string ~key data)) in
      let prk = hmac salt (hmac (hmac (Subscription.secret subscription) shared) ("WebPush: info\000" ^ receiver ^ public ^ "\001")) in
      let cek = Mirage_crypto.AES.GCM.of_secret (String.sub (hmac prk "Content-Encoding: aes128gcm\000\001") 0 16) in
      let nonce = String.sub (hmac prk "Content-Encoding: nonce\000\001") 0 12 in
      Ok
        (String.concat ""
           [ salt; "\000\000\016\000\065"; public; Mirage_crypto.AES.GCM.authenticate_encrypt ~key:cek ~nonce (plaintext ^ "\002") ])
