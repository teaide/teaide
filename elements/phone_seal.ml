(** The phone's end of a sealed stream, byte for byte [Cloud_seal.Channel.vouched]: X25519, HKDF-SHA256, PBKDF2 and SHA-256 from
    WebCrypto, ChaCha20-Poly1305 from [@noble/ciphers]. The phone always opens; so does a guest, with its invite's proof
    and door key as [Cloud_seal.Invited] gives them. *)

type octets
type buffer
type key
type subtle
type aead
type pair = { publicKey : key; privateKey : key }
type named = { name : string }
type agreeing = { name : string; public : key }
type deriving = { name : string; hash : string; salt : octets; info : octets }
type stretching = { name : string; hash : string; salt : octets; iterations : int }
type jwk = { kty : string; crv : string; d : string; x : string }

(** A device's own keys as JWK, the form IndexedDB keeps in every browser: WebKit never stores an X25519 CryptoKey. *)
type held = { sign : jwk; box : jwk }

external sized : int -> octets = "Uint8Array" [@@mel.new]
external viewed : buffer -> octets = "Uint8Array" [@@mel.new]
external length : octets -> int = "length" [@@mel.get]
external at : octets -> int -> int = "" [@@mel.get_index]
external put : octets -> int -> int -> unit = "" [@@mel.set_index]
external slice : octets -> int -> int -> octets = "slice" [@@mel.send]
external place : octets -> octets -> int -> unit = "set" [@@mel.send]
external subtle : subtle = "subtle" [@@mel.scope "crypto"]

external generated : subtle -> named -> (_[@mel.as {json|false|json}]) -> string array -> pair Js.Promise.t = "generateKey" [@@mel.send]
external exported : subtle -> (_[@mel.as "raw"]) -> key -> buffer Js.Promise.t = "exportKey" [@@mel.send]
external extractable : subtle -> named -> (_[@mel.as {json|true|json}]) -> string array -> pair Js.Promise.t = "generateKey" [@@mel.send]
external written : subtle -> (_[@mel.as "jwk"]) -> key -> jwk Js.Promise.t = "exportKey" [@@mel.send]
external imported : subtle -> (_[@mel.as "raw"]) -> octets -> named -> (_[@mel.as {json|true|json}]) -> string array -> key Js.Promise.t = "importKey" [@@mel.send]
external material : subtle -> (_[@mel.as "raw"]) -> octets -> (_[@mel.as "HKDF"]) -> (_[@mel.as {json|false|json}]) -> string array -> key Js.Promise.t = "importKey" [@@mel.send]
external password : subtle -> (_[@mel.as "raw"]) -> octets -> (_[@mel.as "PBKDF2"]) -> (_[@mel.as {json|false|json}]) -> string array -> key Js.Promise.t = "importKey" [@@mel.send]
external stretched : subtle -> stretching -> key -> int -> buffer Js.Promise.t = "deriveBits" [@@mel.send]
external secret : subtle -> (_[@mel.as "jwk"]) -> jwk -> named -> (_[@mel.as {json|false|json}]) -> string array -> key Js.Promise.t = "importKey" [@@mel.send]
external agreed : subtle -> agreeing -> key -> int -> buffer Js.Promise.t = "deriveBits" [@@mel.send]
external expanded : subtle -> deriving -> key -> int -> buffer Js.Promise.t = "deriveBits" [@@mel.send]
external digested : subtle -> (_[@mel.as "SHA-256"]) -> octets -> buffer Js.Promise.t = "digest" [@@mel.send]
external signed : subtle -> named -> key -> octets -> buffer Js.Promise.t = "sign" [@@mel.send]
external chacha : octets -> octets -> aead = "chacha20poly1305" [@@mel.module "@noble/ciphers/chacha.js"]
external encrypt : aead -> octets -> octets = "encrypt" [@@mel.send]
external decrypt : aead -> octets -> octets = "decrypt" [@@mel.send]

type encoder
type decoder

external encoder : unit -> encoder = "TextEncoder" [@@mel.new]
external encode : encoder -> string -> octets = "encode" [@@mel.send]
external decoder : unit -> decoder = "TextDecoder" [@@mel.new]
external decode : decoder -> octets -> string = "decode" [@@mel.send]
external from_binary : string -> string = "atob"
external to_binary : string -> string = "btoa"
external char_code : string -> int -> int = "charCodeAt" [@@mel.send]
external of_char_code : int -> string = "fromCharCode" [@@mel.scope "String"]

(** Why a sealed frame does not open, or cannot be sealed. *)
type refusal = Forged | Exhausted

(** What a stream proves: a code to stretch over the stream's opening, or octets ready to mix in. *)
type proof = Stretched of string | Held of octets

(** One direction's key and how many frames it has carried. *)
type direction = { key : octets; count : int }

(** A stream's two directions, the phone's own first. *)
type channel = { outgoing : direction; incoming : direction }

(** A device's own keys: [sign] signs its challenges, [box] agrees its streams' keys. Never extractable. *)
type keys = { sign : pair; box : pair }

let text words = encode (encoder ()) words
let words octets = decode (decoder ()) octets

let joined parts =
  let whole = sized (List.fold_left (fun sum part -> sum + length part) 0 parts) in
  ignore (List.fold_left (fun offset part -> place whole part offset; offset + length part) 0 parts);
  whole

let encoded octets =
  let binary = String.concat "" (List.init (length octets) (fun index -> of_char_code (at octets index))) in
  let plain = to_binary binary in
  let trimmed = match String.index_opt plain '=' with Some cut -> String.sub plain 0 cut | None -> plain in
  String.map (function '+' -> '-' | '/' -> '_' | c -> c) trimmed

let decoded text =
  match String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' -> true | _ -> false) text && String.length text mod 4 <> 1 with
  | false -> None
  | true ->
      let standard = String.map (function '-' -> '+' | '_' -> '/' | c -> c) text in
      let padded = standard ^ String.make ((4 - (String.length standard mod 4)) mod 4) '=' in
      let binary = from_binary padded in
      let octets = sized (String.length binary) in
      String.iteri (fun index _ -> put octets index (char_code binary index)) binary;
      Some octets

let fresh () =
  Js.Promise.then_
    (fun sign -> Js.Promise.then_ (fun box -> Js.Promise.resolve { sign; box }) (generated subtle { name = "X25519" } [| "deriveBits" |]))
    (generated subtle { name = "Ed25519" } [| "sign"; "verify" |])

let raw key = Js.Promise.then_ (fun buffer -> Js.Promise.resolve (viewed buffer)) (exported subtle key)

let given ~sign ~sign_public ~box ~box_public =
  let jwk crv d x = { kty = "OKP"; crv; d; x } in
  Js.Promise.all2
    ( secret subtle (jwk "Ed25519" sign sign_public) { name = "Ed25519" } [| "sign" |],
      secret subtle (jwk "X25519" box box_public) { name = "X25519" } [| "deriveBits" |] )
  |> Js.Promise.then_ (fun (signing, boxing) ->
         Js.Promise.all2 (imported subtle (Option.get (decoded sign_public)) { name = "Ed25519" } [| "verify" |], imported subtle (Option.get (decoded box_public)) { name = "X25519" } [||])
         |> Js.Promise.then_ (fun (sign_key, box_key) ->
                Js.Promise.resolve { sign = { publicKey = sign_key; privateKey = signing }; box = { publicKey = box_key; privateKey = boxing } }))

let held () =
  Js.Promise.all2 (extractable subtle { name = "Ed25519" } [| "sign"; "verify" |], extractable subtle { name = "X25519" } [| "deriveBits" |])
  |> Js.Promise.then_ (fun ((sign : pair), (box : pair)) -> Js.Promise.all2 (written subtle sign.privateKey, written subtle box.privateKey))
  |> Js.Promise.then_ (fun (sign, box) -> Js.Promise.resolve ({ sign; box } : held))

let holding (held : held) = given ~sign:held.sign.d ~sign_public:held.sign.x ~box:held.box.d ~box_public:held.box.x

let hello_given ~secret:d ~public:x =
  Js.Promise.all2
    (secret subtle { kty = "OKP"; crv = "X25519"; d; x } { name = "X25519" } [| "deriveBits" |], imported subtle (Option.get (decoded x)) { name = "X25519" } [||])
  |> Js.Promise.then_ (fun (privateKey, publicKey) -> Js.Promise.resolve { publicKey; privateKey })

let hello () = generated subtle { name = "X25519" } [| "deriveBits" |]
let digest octets = Js.Promise.then_ (fun buffer -> Js.Promise.resolve (viewed buffer)) (digested subtle octets)
let rounds = 1_000_000
let pairing code = Js.Promise.resolve (Stretched code)
let asking () = Js.Promise.then_ (fun octets -> Js.Promise.resolve (Held octets)) (digest (text "teaide phone v0 asking"))

let key credential =
  Js.Promise.then_
    (fun ikm -> Js.Promise.then_ (fun buffer -> Js.Promise.resolve (viewed buffer)) (expanded subtle { name = "HKDF"; hash = "SHA-256"; salt = sized 0; info = text "teaide phone v0 paired" } ikm 256))
    (material subtle (text credential) [| "deriveBits" |])

let paired credential = Js.Promise.then_ (fun octets -> Js.Promise.resolve (Held octets)) (key credential)

let guest info secret =
  let ( let* ) promise next = Js.Promise.then_ next promise in
  let* hashed = digest (text secret) in
  let nibble value = String.make 1 "0123456789abcdef".[value] in
  let hex = String.concat "" (List.init (length hashed) (fun index -> nibble (at hashed index lsr 4) ^ nibble (at hashed index land 15))) in
  let* ikm = material subtle (text hex) [| "deriveBits" |] in
  let* buffer = expanded subtle { name = "HKDF"; hash = "SHA-256"; salt = text "teaide guest v0"; info = text info } ikm 256 in
  Js.Promise.resolve (viewed buffer)

let invited secret = Js.Promise.then_ (fun octets -> Js.Promise.resolve (Held octets)) (guest "teaide guest v0 invited" secret)
let door secret = guest "teaide guest v0 door" secret
let sign keys message = Js.Promise.then_ (fun buffer -> Js.Promise.resolve (viewed buffer)) (signed subtle { name = "Ed25519" } keys.sign.privateKey message)

let canonical typed =
  let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ" in
  let folded =
    String.to_seq (String.uppercase_ascii typed)
    |> Seq.filter (fun c -> not (List.mem c [ ' '; '-'; '\t' ]))
    |> Seq.map (function 'O' -> '0' | 'I' | 'L' -> '1' | c -> c)
    |> String.of_seq
  in
  match String.length folded = 8 && String.for_all (String.contains alphabet) folded with true -> Some folded | false -> None

let vouched keys ~hello ~peer ~answer ~proof =
  let ( let* ) promise next = Js.Promise.then_ next promise in
  let* peer_key = imported subtle peer { name = "X25519" } [||] in
  let* answer_key = imported subtle answer { name = "X25519" } [||] in
  let* fresh = agreed subtle { name = "X25519"; public = answer_key } hello.privateKey 256 in
  let* lasting = agreed subtle { name = "X25519"; public = peer_key } keys.box.privateKey 256 in
  let* mine = raw keys.box.publicKey in
  let* opened = raw hello.publicKey in
  let transcript = joined [ opened; answer; mine; peer ] in
  let* proven =
    match proof with
    | Held octets -> Js.Promise.resolve octets
    | Stretched code ->
        let* stretching = password subtle (text code) [| "deriveBits" |] in
        let* buffer =
          stretched subtle { name = "PBKDF2"; hash = "SHA-256"; salt = joined [ text "teaide phone v0 pairing\n"; transcript ]; iterations = rounds } stretching 256
        in
        Js.Promise.resolve (viewed buffer)
  in
  let* ikm = material subtle (joined [ viewed fresh; viewed lasting; proven ]) [| "deriveBits" |] in
  let* okm =
    expanded subtle
      { name = "HKDF"; hash = "SHA-256"; salt = text "teaide phone v0 channel"; info = joined [ text "teaide phone v0 keys"; opened; answer; mine; peer ] }
      ikm 512
  in
  let whole = viewed okm in
  Js.Promise.resolve { outgoing = { key = slice whole 0 32; count = 0 }; incoming = { key = slice whole 32 64; count = 0 } }

let nonce count =
  let bytes = sized 12 in
  List.iter (fun shift -> put bytes (11 - shift) ((count lsr (8 * shift)) land 0xff)) [ 0; 1; 2; 3 ];
  bytes

let seal channel plain =
  match channel.outgoing.count with
  | count when count = max_int -> Error Exhausted
  | count -> Ok ({ channel with outgoing = { channel.outgoing with count = count + 1 } }, encrypt (chacha channel.outgoing.key (nonce count)) plain)

let unseal channel sealed =
  match channel.incoming.count with
  | count when count = max_int -> Error Exhausted
  | count -> (
      match decrypt (chacha channel.incoming.key (nonce count)) sealed with
      | plain -> Ok ({ channel with incoming = { channel.incoming with count = count + 1 } }, plain)
      | exception _ -> Error Forged)
