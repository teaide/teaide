open QCheck2

let octets size = Gen.string_size ~gen:Gen.char (Gen.pure size)
let scalar = Gen.map (fun tail -> "\001" ^ tail) (octets 31)

let keypair scalar =
  match Mirage_crypto_ec.P256.Dh.secret_of_octets scalar with
  | Ok pair -> pair
  | Error _ -> Test.fail_reportf "%S is not a P-256 scalar" scalar

let shape endpoint p256dh auth =
  `Assoc [ ("endpoint", `String endpoint); ("keys", `Assoc [ ("p256dh", `String p256dh); ("auth", `String auth) ]) ]

let subscribing endpoint public auth =
  shape endpoint
    (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet public)
    (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet auth)

let parsed ?also json =
  match Push.Subscription.parse ?also json with
  | Ok subscription -> subscription
  | Error (`Subscription _) -> Test.fail_reportf "%s did not parse" (Yojson.Safe.to_string json)

let example () =
  parsed ~also:"https://push.example.net"
    (shape "https://push.example.net/push/JzLQ3raZJfFBR0aqvOMsLrt54w4rJUsV"
       "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4" "BTBZMqHH6r4Tts7J_aSIgg")

let encrypted = function
  | Ok body -> body
  | Error (`Message (Push.Message.Too_long length)) -> Test.fail_reportf "a %d-byte plaintext was refused" length

let decrypt ~secret ~public ~auth body =
  let hmac key data = Digestif.SHA256.(to_raw_string (hmac_string ~key data)) in
  let keyid = String.sub body 21 (Char.code body.[20]) in
  Option.bind (Result.to_option (Mirage_crypto_ec.P256.Dh.key_exchange secret keyid)) (fun shared ->
      let prk = hmac (String.sub body 0 16) (hmac (hmac auth shared) ("WebPush: info\000" ^ public ^ keyid ^ "\001")) in
      let start = 21 + String.length keyid in
      Option.bind
        (Mirage_crypto.AES.GCM.authenticate_decrypt
           ~key:(Mirage_crypto.AES.GCM.of_secret (String.sub (hmac prk "Content-Encoding: aes128gcm\000\001") 0 16))
           ~nonce:(String.sub (hmac prk "Content-Encoding: nonce\000\001") 0 12)
           (String.sub body start (String.length body - start)))
        (fun padded -> if String.ends_with ~suffix:"\002" padded then Some (String.sub padded 0 (String.length padded - 1)) else None))

let label = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9'; pure '-' ]) (int_range 1 12))

let known =
  Gen.(
    oneof
      [
        pure "fcm.googleapis.com";
        pure "android.googleapis.com";
        pure "updates.push.services.mozilla.com";
        map (fun label -> label ^ ".push.services.mozilla.com") label;
        pure "web.push.apple.com";
        map (fun label -> label ^ ".push.apple.com") label;
        map (fun label -> label ^ ".notify.windows.com") label;
      ])

let path =
  Gen.(
    map2
      (fun segments query -> "/" ^ String.concat "/" segments ^ query)
      (list_size (int_range 0 4)
         (string_size
            ~gen:(oneof [ char_range 'a' 'z'; char_range 'A' 'Z'; char_range '0' '9'; oneof_list [ '-'; '_'; ':'; '@'; '.'; '%' ] ])
            (int_range 0 16)))
      (oneof [ pure ""; map (fun token -> "?token=" ^ token) (string_size ~gen:(char_range 'a' 'z') (int_range 1 10)) ]))

let () =
  Pbt.run
    [
      Test.make ~name:"the RFC 8291 section 5 example comes out byte for byte" ~count:1 Gen.unit (fun () ->
          let subscription = example () in
          let body =
            encrypted
              (Push.Message.encrypt
                 ~salt:(Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet "DGv6ra1nlYgDCS1FRnbzlw")
                 ~sender:(Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")
                 subscription "When I grow up, I want to be a watermelon")
          in
          Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet body
          = String.concat ""
              [
                "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml";
                "mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT";
                "pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN";
              ]
          && decrypt
               ~secret:(fst (keypair (Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet "q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94")))
               ~public:(Push.Subscription.key subscription) ~auth:(Push.Subscription.secret subscription) body
             = Some "When I grow up, I want to be a watermelon");
      Test.make ~name:"a message decrypts back for the browser, one record of rs 4096 keyed by the sender's point, fresh each time"
        ~count:(Pbt.count 200)
        ~print:(fun (text, _, _, _) -> Printf.sprintf "%d bytes: %S" (String.length text) text)
        Gen.(
          quad
            (oneof_weighted
               [
                 (3, Pbt.utf8);
                 (2, map (String.concat "") (list_size (int_range 0 5) Pbt.utf8));
                 (3, string_size ~gen:char (int_range 0 3993));
                 (1, string_size ~gen:char (pure 3993));
               ])
            scalar (octets 16) (pair scalar (octets 16)))
        (fun (text, receiver, auth, (sender, salt)) ->
          let secret, public = keypair receiver in
          let subscription = parsed (subscribing "https://fcm.googleapis.com/fcm/send/abc" public auth) in
          let body = encrypted (Push.Message.encrypt ~salt ~sender subscription text) in
          let fresh = encrypted (Push.Message.encrypt subscription text) and again = encrypted (Push.Message.encrypt subscription text) in
          String.length body = 86 + String.length text + 1 + 16
          && String.sub body 0 16 = salt
          && String.get_int32_be body 16 = 4096l
          && body.[20] = '\065'
          && String.sub body 21 65 = snd (keypair sender)
          && decrypt ~secret ~public ~auth body = Some text
          && decrypt ~secret ~public ~auth fresh = Some text
          && decrypt ~secret ~public ~auth again = Some text
          && String.get_int32_be fresh 16 = 4096l
          && fresh.[20] = '\065'
          && Result.is_ok (Mirage_crypto_ec.P256.Dsa.pub_of_octets (String.sub fresh 21 65))
          && String.sub fresh 0 16 <> String.sub again 0 16
          && String.sub fresh 21 65 <> String.sub again 21 65);
      Test.make ~name:"a plaintext past 3993 bytes is refused with its length" ~count:(Pbt.count 50) ~print:Print.int
        Gen.(oneof [ pure 3994; int_range 3994 20_000 ])
        (fun length ->
          match Push.Message.encrypt (example ()) (String.make length 'x') with
          | Error (`Message (Push.Message.Too_long refused)) -> refused = length
          | Ok _ -> false);
      Test.make ~name:"the VAPID header is an ES256 JWT that verifies with k and claims the given aud, exp and sub" ~count:(Pbt.count 200)
        ~print:Print.(quad string string string int)
        Gen.(
          quad scalar
            (oneof_list [ "https://fcm.googleapis.com"; "https://web.push.apple.com"; "http://127.0.0.1:5555" ])
            Pbt.utf8 (int_range 0 4_000_000_000))
        (fun (scalar, audience, subject, expires) ->
          match Push.Vapid.of_octets scalar with
          | Error (`Vapid Push.Vapid.Not_a_key) -> false
          | Ok key ->
              let header = Push.Vapid.authorization key ~audience ~subject:("mailto:" ^ subject) ~expires:(float_of_int expires +. 0.75) in
              Scanf.sscanf header "vapid t=%[^,], k=%s%!" (fun token public ->
                  match String.split_on_char '.' token with
                  | [ protected; claims; signature ] ->
                      let sorted segment =
                        match Yojson.Safe.from_string (Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet segment) with
                        | `Assoc fields -> List.sort compare fields
                        | _ -> []
                      in
                      let signature = Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet signature in
                      public = Push.Vapid.public_key key
                      && String.length (Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet public) = 65
                      && String.for_all
                           (fun c -> (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || String.contains "-_." c)
                           token
                      && sorted protected = [ ("alg", `String "ES256"); ("typ", `String "JWT") ]
                      && sorted claims = [ ("aud", `String audience); ("exp", `Int expires); ("sub", `String ("mailto:" ^ subject)) ]
                      && String.length signature = 64
                      && Result.fold
                           ~error:(fun _ -> false)
                           ~ok:(fun point ->
                             Mirage_crypto_ec.P256.Dsa.verify ~key:point
                               (String.sub signature 0 32, String.sub signature 32 32)
                               Digestif.SHA256.(to_raw_string (digest_string (protected ^ "." ^ claims))))
                           (Mirage_crypto_ec.P256.Dsa.pub_of_octets (Base64.decode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet public))
                      && Push.Vapid.to_octets key = scalar
                      && Result.map Push.Vapid.public_key (Push.Vapid.of_octets (Push.Vapid.to_octets key)) = Ok public
                  | _ -> false));
      Test.make ~name:"generated VAPID keys differ and survive to_octets and of_octets" ~count:(Pbt.count 20) Gen.unit (fun () ->
          let one = Push.Vapid.generate () and other = Push.Vapid.generate () in
          Push.Vapid.public_key one <> Push.Vapid.public_key other
          && String.length (Push.Vapid.to_octets one) = 32
          && Result.map Push.Vapid.public_key (Push.Vapid.of_octets (Push.Vapid.to_octets one)) = Ok (Push.Vapid.public_key one));
      Test.make ~name:"of_octets refuses wrong lengths, zero and scalars from the group order up" ~count:(Pbt.count 200)
        ~print:(fun octets -> Printf.sprintf "%d bytes: %S" (String.length octets) octets)
        (let order =
           String.init 32 (fun at ->
               Char.chr (int_of_string ("0x" ^ String.sub "ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551" (2 * at) 2)))
         in
         Gen.(
           oneof
             [
               string_size ~gen:char (oneof [ int_range 0 31; int_range 33 80 ]);
               pure (String.make 32 '\000');
               pure (String.make 32 '\255');
               pure order;
               map (fun tail -> "\255\255\255\255\001" ^ tail) (octets 27);
             ]))
        (fun octets -> match Push.Vapid.of_octets octets with Error (`Vapid Push.Vapid.Not_a_key) -> true | Ok _ -> false);
      Test.make ~name:"every known push service is accepted with its origin as audience, refused over http, and round-trips through to_json"
        ~count:(Pbt.count 300)
        ~print:(fun (host, path, _, _) -> host ^ path)
        Gen.(quad known path scalar (octets 16))
        (fun (host, path, receiver, auth) ->
          let _, public = keypair receiver in
          let subscription = parsed (subscribing ("https://" ^ host ^ path) public auth) in
          let again = parsed (Push.Subscription.to_json subscription) in
          Push.Subscription.endpoint subscription = "https://" ^ host ^ path
          && Push.Subscription.audience subscription = "https://" ^ host
          && Push.Subscription.key subscription = public
          && Push.Subscription.secret subscription = auth
          && Push.Subscription.to_json again = Push.Subscription.to_json subscription
          && Push.Subscription.endpoint again = Push.Subscription.endpoint subscription
          && Push.Subscription.audience again = Push.Subscription.audience subscription
          && Push.Subscription.key again = public
          && Push.Subscription.secret again = auth
          && Push.Subscription.parse (subscribing ("http://" ^ host ^ path) public auth)
             = Error (`Subscription (Push.Subscription.Not_https ("http://" ^ host ^ path))));
      Test.make ~name:"hosts that only look like push services are Unknown_service" ~count:(Pbt.count 300)
        ~print:(fun (host, path, _) -> host ^ path)
        Gen.(
          triple
            (oneof
               [
                 map (fun known -> known ^ ".evil.example") known;
                 map (fun label -> label ^ "push.apple.com") label;
                 map (fun label -> label ^ "push.services.mozilla.com") label;
                 map (fun label -> label ^ "notify.windows.com") label;
                 map (fun label -> label ^ ".fcm.googleapis.com") label;
                 map (fun label -> label ^ ".example") label;
                 oneof_list [ "push.apple.com"; "notify.windows.com"; "push.services.mozilla.com"; "googleapis.com"; "" ];
                 map (fun known -> known ^ ".") known;
                 map (fun known -> known ^ ":") known;
                 map2 (fun known evil -> known ^ ":443@" ^ evil ^ ".example") known label;
                 map2 (fun known evil -> evil ^ ".example@" ^ known) known label;
                 map (fun known -> known ^ "\\@evil.example") known;
                 map (fun known -> known ^ "%2f@evil.example") known;
               ])
            path scalar)
        (fun (host, path, receiver) ->
          match Push.Subscription.parse (subscribing ("https://" ^ host ^ path) (snd (keypair receiver)) (String.make 16 'a')) with
          | Error (`Subscription (Push.Subscription.Unknown_service _)) -> true
          | Ok _ | Error (`Subscription (Not_json | Not_https _ | Bad_key | Bad_secret)) -> false);
      Test.make ~name:"a look-alike host is refused carrying that host" ~count:1 Gen.unit (fun () ->
          let refused host =
            Push.Subscription.parse
              (subscribing ("https://" ^ host ^ "/send/x") (Push.Subscription.key (example ())) (Push.Subscription.secret (example ())))
            = Error (`Subscription (Push.Subscription.Unknown_service host))
          in
          refused "fcm.googleapis.com.evil.example" && refused "evilpush.apple.com" && refused "push.example.net");
      Test.make ~name:"a bad p256dh is Bad_key and a bad auth is Bad_secret" ~count:(Pbt.count 300)
        ~print:(fun (key, auth, _) -> Printf.sprintf "p256dh %S auth %S" key auth)
        Gen.(
          let valid = map (fun receiver -> Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (snd (keypair receiver))) scalar in
          oneof
            [
              map2
                (fun key auth -> (key, Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet auth, Push.Subscription.Bad_key))
                (oneof
                   [
                     map
                       (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet)
                       (string_size ~gen:char (oneof [ int_range 0 64; int_range 66 100 ]));
                     map (fun tail -> Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet ("\004" ^ tail)) (octets 64);
                     map2
                       (fun receiver first ->
                         Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet
                           (String.make 1 first ^ String.sub (snd (keypair receiver)) 1 64))
                       scalar
                       (oneof_list [ '\000'; '\002'; '\003'; '\005'; '\006'; '\007' ]);
                     map
                       (fun receiver ->
                         Result.fold ~error:(fun _ -> "")
                           ~ok:(fun key ->
                             Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet
                               Mirage_crypto_ec.P256.Dsa.(pub_to_octets ~compress:true (pub_of_priv key)))
                           (Mirage_crypto_ec.P256.Dsa.priv_of_octets receiver))
                       scalar;
                     map (fun key -> "*" ^ key) valid;
                     map (fun key -> key ^ "*") valid;
                     map (fun key -> String.sub key 0 10 ^ " " ^ String.sub key 10 (String.length key - 10)) valid;
                     map (fun key -> key ^ "A") valid;
                   ])
                (octets 16);
              map2
                (fun key auth -> (key, auth, Push.Subscription.Bad_secret))
                valid
                (oneof
                   [
                     map
                       (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet)
                       (string_size ~gen:char (oneof [ int_range 0 15; int_range 17 70 ]));
                     map (fun auth -> "*" ^ Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet auth) (octets 16);
                     map (fun auth -> Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet auth ^ "+") (octets 16);
                     map (fun auth -> Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet auth ^ "A") (octets 16);
                   ]);
            ])
        (fun (key, auth, refusal) -> Push.Subscription.parse (shape "https://fcm.googleapis.com/x" key auth) = Error (`Subscription refusal));
      Test.make ~name:"the also origin is accepted, over http too, and only exactly that origin" ~count:(Pbt.count 200)
        ~print:Print.(triple int int string)
        Gen.(triple (int_range 1 65535) (int_range 1 65535) path)
        (fun (port, other, path) ->
          let also = Printf.sprintf "http://127.0.0.1:%d" port in
          let json endpoint = subscribing endpoint (Push.Subscription.key (example ())) (Push.Subscription.secret (example ())) in
          let refused endpoint origin =
            Push.Subscription.parse ?also:origin (json endpoint) = Error (`Subscription (Push.Subscription.Not_https endpoint))
          in
          Push.Subscription.audience (parsed ~also (json (also ^ path))) = also
          && Push.Subscription.endpoint (parsed ~also (json (also ^ path))) = also ^ path
          && Push.Subscription.audience (parsed ~also (json also)) = also
          && (port = other || refused (also ^ path) (Some (Printf.sprintf "http://127.0.0.1:%d" other)))
          && refused (also ^ path) None
          && refused (Printf.sprintf "http://127.0.0.1:%d0%s" port path) (Some also)
          && refused (Printf.sprintf "http://127.0.0.1:%d@evil.example%s" port path) (Some also)
          && refused (Printf.sprintf "http://127.0.0.10:%d%s" port path) (Some also)
          && refused (Printf.sprintf "http://localhost:%d%s" port path) (Some also));
      Test.make ~name:"anything but an object with endpoint, keys.p256dh and keys.auth strings is Not_json" ~count:(Pbt.count 300)
        ~print:Yojson.Safe.to_string
        Gen.(
          oneof
            [
              Pbt.json;
              pure (`Assoc [ ("endpoint", `String "https://fcm.googleapis.com/x") ]);
              pure (`Assoc [ ("endpoint", `Int 1); ("keys", `Assoc [ ("p256dh", `String "a"); ("auth", `String "b") ]) ]);
              pure (`Assoc [ ("endpoint", `String "https://fcm.googleapis.com/x"); ("keys", `List []) ]);
              pure (`Assoc [ ("endpoint", `String "https://fcm.googleapis.com/x"); ("keys", `Assoc [ ("p256dh", `String "a") ]) ]);
              pure (`Assoc [ ("endpoint", `String "https://fcm.googleapis.com/x"); ("keys", `Assoc [ ("p256dh", `Null); ("auth", `String "b") ]) ]);
              pure (`String "https://fcm.googleapis.com/x");
            ])
        (fun json -> Push.Subscription.parse json = Error (`Subscription Push.Subscription.Not_json));
      Test.make ~name:"a key file is created with mode 0600 on first load and read back after" ~count:(Pbt.count 5) Gen.unit (fun () ->
          let directory = Filename.temp_dir "push" "keys" in
          let path = Filename.concat directory "vapid" in
          let first, second =
            Lwt_main.run
              (let open Lwt.Syntax in
               let* first = Push.Keys.get (Push.Keys.lazily (File path)) in
               let+ second = Push.Keys.get (Push.Keys.lazily (File path)) in
               (first, second))
          in
          let mode = (Unix.stat path).st_perm and stored = In_channel.with_open_bin path In_channel.input_all in
          Sys.remove path;
          Unix.rmdir directory;
          match (first, second) with
          | Ok (first, Push.Keys.In_file _), Ok (second, Push.Keys.In_file _) ->
              mode = 0o600
              && Push.Vapid.to_octets first = Push.Vapid.to_octets second
              && Push.Vapid.public_key first = Push.Vapid.public_key second
              && String.trim stored = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (Push.Vapid.to_octets first)
          | (Ok _ | Error (`Keys _ | `Keychain _)), _ -> false);
      Test.make ~name:"a key file that holds no key is Unreadable" ~count:(Pbt.count 100) ~print:Print.string
        Gen.(
          oneof
            [
              map (fun text -> "#" ^ text) Pbt.utf8;
              map (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet) (string_size ~gen:char (oneof [ int_range 0 31; int_range 33 64 ]));
              pure (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (String.make 32 '\000'));
              pure (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet (String.make 32 '\255'));
              pure "";
            ])
        (fun garbage ->
          let path = Filename.temp_file "push" "garbage" in
          Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel garbage);
          let result = Lwt_main.run (Push.Keys.get (Push.Keys.lazily (File path))) in
          Sys.remove path;
          match result with Error (`Keys (Push.Keys.Unreadable _)) -> true | Ok _ | Error (`Keys (Unwritable _) | `Keychain _) -> false);
      Test.make ~name:"a key file whose grandparent directory is missing is Unwritable" ~count:1 Gen.unit (fun () ->
          let directory = Filename.temp_dir "push" "gone" in
          Unix.rmdir directory;
          match Lwt_main.run (Push.Keys.get (Push.Keys.lazily (File (List.fold_left Filename.concat directory [ "teaide"; "push"; "vapid" ])))) with
          | Error (`Keys (Push.Keys.Unwritable _)) -> true
          | Ok _ | Error (`Keys (Unreadable _) | `Keychain _) -> false);
      Test.make ~name:"a lazy key touches nothing until the first get, and every later get is that key" ~count:(Pbt.count 5) Gen.unit (fun () ->
          let directory = Filename.temp_dir "push" "lazy" in
          let path = List.fold_left Filename.concat directory [ "teaide"; "push"; "vapid" ] in
          let keys = Push.Keys.lazily (File path) in
          let untouched = not (Sys.file_exists (Filename.concat directory "teaide")) in
          let first = Lwt_main.run (Push.Keys.get keys) in
          let made = Sys.file_exists path in
          Sys.remove path;
          let second = Lwt_main.run (Push.Keys.get keys) in
          Unix.rmdir (Filename.dirname path);
          Unix.rmdir (Filename.dirname (Filename.dirname path));
          Unix.rmdir directory;
          match (first, second) with
          | Ok (first, _), Ok (second, _) -> untouched && made && Push.Vapid.public_key first = Push.Vapid.public_key second
          | (Ok _ | Error (`Keys _ | `Keychain _)), _ -> false);
      Test.make ~name:"with no login keychain, or TEAIDE_KEYCHAIN=off, the Keychain store keeps the key in its file and never runs security"
        ~count:(Pbt.count 4) ~print:Print.bool Gen.bool (fun turned_off ->
          let directory = Filename.temp_dir "push" "nokeychain" in
          let stubs = Filename.concat directory "bin" and calls = Filename.concat directory "calls" in
          Unix.mkdir stubs 0o700;
          Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_binary ] 0o700 (Filename.concat stubs "security") (fun channel ->
              Out_channel.output_string channel (Printf.sprintf "#!/bin/sh\necho \"$@\" >> %s\nexit 44\n" (Filename.quote calls)));
          let saved = List.map (fun name -> (name, Option.value ~default:"" (Sys.getenv_opt name))) [ "HOME"; "PATH"; "TEAIDE_KEYCHAIN" ] in
          Unix.putenv "HOME" (Filename.concat directory "home");
          Unix.putenv "PATH" (stubs ^ ":/usr/bin:/bin");
          Unix.putenv "TEAIDE_KEYCHAIN" (match turned_off with true -> "off" | false -> "");
          let file = Filename.concat directory "vapid" in
          let result = Lwt_main.run (Push.Keys.get (Push.Keys.lazily (Keychain { otherwise = file }))) in
          List.iter (fun (name, value) -> Unix.putenv name value) saved;
          let called = Sys.file_exists calls and kept = Sys.file_exists file in
          List.iter (fun path -> if Sys.file_exists path then Sys.remove path) [ calls; file; Filename.concat stubs "security" ];
          Unix.rmdir stubs;
          Unix.rmdir directory;
          match result with
          | Ok (_, Push.Keys.Instead_of_keychain { path; _ }) -> path = file && kept && not called
          | Ok (_, (In_keychain | In_file _)) | Error (`Keys _ | `Keychain _) -> false);
      Test.make ~name:"with a login keychain, security names it explicitly in every call" ~count:(Pbt.count 3) Gen.unit (fun () ->
          let directory = Filename.temp_dir "push" "keychain" in
          let stubs = Filename.concat directory "bin" and calls = Filename.concat directory "calls" in
          let keychains = List.fold_left Filename.concat directory [ "home"; "Library"; "Keychains" ] in
          List.iter (fun folder -> Unix.mkdir folder 0o700)
            [ stubs; Filename.concat directory "home"; Filename.dirname keychains; keychains ];
          let login = Filename.concat keychains "login.keychain-db" in
          Out_channel.with_open_bin login ignore;
          Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_binary ] 0o700 (Filename.concat stubs "security") (fun channel ->
              Out_channel.output_string channel
                (Printf.sprintf "#!/bin/sh\necho \"$@\" >> %s\ncat >> %s\ncase \"$1\" in find-generic-password) exit 44;; esac\nexit 0\n"
                   (Filename.quote calls) (Filename.quote calls)));
          let saved = List.map (fun name -> (name, Option.value ~default:"" (Sys.getenv_opt name))) [ "HOME"; "PATH"; "TEAIDE_KEYCHAIN" ] in
          Unix.putenv "HOME" (Filename.concat directory "home");
          Unix.putenv "PATH" (stubs ^ ":/usr/bin:/bin");
          Unix.putenv "TEAIDE_KEYCHAIN" "";
          let result = Lwt_main.run (Push.Keys.get (Push.Keys.lazily (Keychain { otherwise = Filename.concat directory "vapid" }))) in
          List.iter (fun (name, value) -> Unix.putenv name value) saved;
          let said = In_channel.with_open_bin calls In_channel.input_all in
          List.iter Sys.remove [ calls; login; Filename.concat stubs "security" ];
          List.iter Unix.rmdir [ stubs; keychains; Filename.dirname keychains; Filename.concat directory "home"; directory ];
          let lines = List.filter (fun line -> line <> "") (String.split_on_char '\n' said) in
          match result with
          | Ok (_, Push.Keys.In_keychain) ->
              List.length lines = 3
              && List.for_all (fun line -> String.ends_with ~suffix:login line || String.ends_with ~suffix:(Printf.sprintf "\"%s\"" login) line || line = "-i") lines
          | Ok (_, (In_file _ | Instead_of_keychain _)) | Error (`Keys _ | `Keychain _) -> false);
      Test.make ~name:"a push service's answer maps to Ok, Gone or Refused, and the request carries the Web Push headers"
        ~count:(Pbt.count 12)
        ~print:(fun (status, _, ttl, text, _, _) -> Printf.sprintf "status %d, ttl %d, %S" status ttl text)
        Gen.(
          tup6
            (oneof_list [ 200; 201; 202; 404; 410; 400; 413; 429; 500 ])
            (oneof_list [ Push.Delivery.Very_low; Low; Normal; High ])
            (int_range (-5) 86_400) Pbt.utf8 scalar (octets 16))
        (fun (status, urgency, ttl, text, receiver, auth) ->
          let secret, public = keypair receiver in
          let listened () =
            let socket = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
            Lwt.map
              (fun () ->
                Lwt_unix.listen socket 1;
                let port = match Lwt_unix.getsockname socket with Unix.ADDR_INET (_, port) -> port | Unix.ADDR_UNIX _ -> 0 in
                let request =
                  let open Lwt.Syntax in
                  let* client, _ = Lwt_unix.accept socket in
                  let input = Lwt_io.of_fd ~mode:Lwt_io.Input client and output = Lwt_io.of_fd ~mode:Lwt_io.Output client in
                  let rec headers lines =
                    let* line = Lwt_io.read_line input in
                    match String.trim line with
                    | "" -> Lwt.return lines
                    | line ->
                        headers
                          (Option.fold ~none:lines
                             ~some:(fun at ->
                               (String.lowercase_ascii (String.sub line 0 at), String.trim (String.sub line (at + 1) (String.length line - at - 1)))
                               :: lines)
                             (String.index_opt line ':'))
                  in
                  let* headers = headers [] in
                  let* () =
                    Option.fold ~none:Lwt.return_unit
                      ~some:(fun _ -> Lwt.bind (Lwt_io.write output "HTTP/1.1 100 Continue\r\n\r\n") (fun () -> Lwt_io.flush output))
                      (List.assoc_opt "expect" headers)
                  in
                  let body = Bytes.create (Option.fold ~none:0 ~some:int_of_string (List.assoc_opt "content-length" headers)) in
                  let* () = Lwt_io.read_into_exactly input body 0 (Bytes.length body) in
                  let* () =
                    Lwt_io.write output
                      (Printf.sprintf "HTTP/1.1 %d Answer\r\nContent-Length: 10\r\nConnection: close\r\n\r\nthe reason" status)
                  in
                  let* () = Lwt_io.flush output in
                  let* () = Lwt_unix.close client in
                  let+ () = Lwt_unix.close socket in
                  (headers, Bytes.to_string body)
                in
                (port, request))
              (Lwt_unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0)))
          in
          let result, headers, body =
            Lwt_main.run
              (let open Lwt.Syntax in
               let* port, request = listened () in
               let also = Printf.sprintf "http://127.0.0.1:%d" port in
               let* result =
                 Push.Delivery.send (Push.Vapid.generate ()) ~subject:"mailto:owner@example.com" ~urgency ~ttl
                   (parsed ~also (subscribing (also ^ "/push/abc") public auth))
                   text
               in
               let+ headers, body = Lwt.pick [ request; Lwt.map (fun () -> ([], "")) (Lwt_unix.sleep 10.) ] in
               (result, headers, body))
          in
          (match result with
          | Ok () -> status >= 200 && status < 300
          | Error (`Delivery Push.Delivery.Gone) -> status = 404 || status = 410
          | Error (`Delivery (Push.Delivery.Refused { status = refused; reason })) ->
              Status.code refused = status && reason = "the reason" && (status < 200 || status >= 300) && status <> 404 && status <> 410
          | Error (`Delivery (Push.Delivery.Unreachable _) | `Message _) -> false)
          && List.assoc_opt "ttl" headers = Some (string_of_int (max 0 ttl))
          && List.assoc_opt "urgency" headers
             = Some (match urgency with Very_low -> "very-low" | Low -> "low" | Normal -> "normal" | High -> "high")
          && List.assoc_opt "content-encoding" headers = Some "aes128gcm"
          && List.assoc_opt "content-type" headers = Some "application/octet-stream"
          && Option.fold ~none:false ~some:(String.starts_with ~prefix:"vapid t=") (List.assoc_opt "authorization" headers)
          && decrypt ~secret ~public ~auth body = Some text);
      Test.make ~name:"a push service nobody listens on is Unreachable" ~count:1 Gen.unit (fun () ->
          let socket = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
          Unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
          let also =
            match Unix.getsockname socket with
            | Unix.ADDR_INET (_, port) -> Printf.sprintf "http://127.0.0.1:%d" port
            | Unix.ADDR_UNIX _ -> "http://127.0.0.1:1"
          in
          Unix.close socket;
          match
            Lwt_main.run
              (Push.Delivery.send (Push.Vapid.generate ()) ~subject:"mailto:owner@example.com" ~urgency:Normal ~ttl:60
                 (parsed ~also (subscribing (also ^ "/push/abc") (Push.Subscription.key (example ())) (Push.Subscription.secret (example ()))))
                 "hello")
          with
          | Error (`Delivery (Push.Delivery.Unreachable _)) -> true
          | Ok () | Error (`Delivery (Push.Delivery.Gone | Refused _) | `Message _) -> false);
    ]
