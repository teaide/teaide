let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets
let decoded text = Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text)

module Public = struct
  type t = Mirage_crypto_ec.Ed25519.pub

  let prefix = "ed25519:"

  let of_string text =
    match String.starts_with ~prefix text with
    | false -> None
    | true ->
        Option.bind
          (decoded (String.sub text (String.length prefix) (String.length text - String.length prefix)))
          (fun octets -> Result.to_option (Mirage_crypto_ec.Ed25519.pub_of_octets octets))

  let to_string key = prefix ^ encoded (Mirage_crypto_ec.Ed25519.pub_to_octets key)
  let equal a b = String.equal (to_string a) (to_string b)
end

module Secret = struct
  type t = Mirage_crypto_ec.Ed25519.priv

  let prefix = "ed25519-secret:"

  let generate () = fst (Mirage_crypto_ec.Ed25519.generate ~g:(Mirage_crypto_rng.create (module Mirage_crypto_rng_unix.Getentropy)) ())
  let public = Mirage_crypto_ec.Ed25519.pub_of_priv
  let written key = prefix ^ encoded (Mirage_crypto_ec.Ed25519.priv_to_octets key)

  let read text =
    let text = String.trim text in
    match String.starts_with ~prefix text with
    | false -> None
    | true ->
        Option.bind
          (decoded (String.sub text (String.length prefix) (String.length text - String.length prefix)))
          (fun octets -> Result.to_option (Mirage_crypto_ec.Ed25519.priv_of_octets octets))
end

module Signature = struct
  type t = string

  let of_string text = Option.bind (decoded text) (fun octets -> if String.length octets = 64 then Some octets else None)
  let to_string = encoded
end

let sign key message = Mirage_crypto_ec.Ed25519.sign ~key message

let verified key signature message =
  match Mirage_crypto_ec.Ed25519.verify ~key signature ~msg:message with true -> Some message | false -> None

type store = Keychain of { otherwise : string } | File of string
type kept = In_keychain | In_file of string | Instead_of_keychain of { path : string; reason : string }
type error = Exists of kept | Absent | Unreadable of string | Unwritable of string

let account = "app-signing"

let of_file path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error report -> Error (`Key (Unreadable report))
  | text -> Option.to_result ~none:(`Key (Unreadable (path ^ " does not hold an ed25519 secret key"))) (Secret.read text)

let filed ~making path kept =
  match (Sys.file_exists path, making) with
  | true, `Making -> Lwt.return_error (`Key (Exists kept))
  | true, `Loading -> Lwt.return (Result.map (fun key -> (key, kept)) (of_file path))
  | false, `Loading -> Lwt.return_error (`Key Absent)
  | false, `Making -> (
      let key = Secret.generate () in
      let rec folders path = match Sys.file_exists path with true -> () | false -> folders (Filename.dirname path); Unix.mkdir path 0o700 in
      match
        folders (Filename.dirname path);
        Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o600 path (fun channel -> output_string channel (Secret.written key ^ "\n"));
        Unix.chmod path 0o600
      with
      | () -> Lwt.return_ok (key, kept)
      | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Lwt.return_error (`Key (Unwritable report)))

let kept ~making store =
  match store with
  | File path -> filed ~making path (In_file path)
  | Keychain { otherwise } ->
      let instead reason = filed ~making otherwise (Instead_of_keychain { path = otherwise; reason }) in
      Lwt.bind (Integration.Keychain.find account) (function
        | Ok (Some stored) -> (
            match making with
            | `Making -> Lwt.return_error (`Key (Exists In_keychain))
            | `Loading -> Lwt.return (Option.to_result ~none:(`Key (Unreadable "the Keychain's app-signing entry is not an ed25519 secret key")) (Option.map (fun key -> (key, In_keychain)) (Secret.read stored))))
        | Ok None -> (
            match (making, Sys.file_exists otherwise) with
            | `Loading, true -> filed ~making otherwise (In_file otherwise)
            | `Loading, false -> Lwt.return_error (`Key Absent)
            | `Making, _ ->
                let key = Secret.generate () in
                Lwt.map
                  (function
                    | Ok () -> Ok (key, In_keychain)
                    | Error (`Keychain error) -> Error (`Key (Unwritable (Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))))
                  (Integration.Keychain.store account (Secret.written key)))
        | Error (`Keychain (Integration.Keychain.Missing place)) -> instead ("this machine has no login keychain at " ^ place)
        | Error (`Keychain (Integration.Keychain.Unavailable why)) -> instead ("the security tool did not start: " ^ why)
        | Error (`Keychain Integration.Keychain.Turned_off) -> instead "TEAIDE_KEYCHAIN is off"
        | Error (`Keychain error) -> Lwt.return_error (`Key (Unreadable (Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))))

let made store = kept ~making:`Making store
let loaded store = kept ~making:`Loading store

let explained = function
  | Exists In_keychain -> "You have a signing key already, in the Keychain."
  | Exists (In_file path | Instead_of_keychain { path; _ }) -> "You have a signing key already, in " ^ path ^ "."
  | Absent -> "You have no signing key yet: make one with teaide app keygen."
  | Unreadable report -> "The signing key could not be read: " ^ report
  | Unwritable report -> "The signing key could not be kept: " ^ report
