type account
type device
type 'kind t = { prefix : string; secret : string }
type bearer = Account of account t | Device of device t

let account_prefix = "acct."
let device_prefix = "dev."
let fresh_account random = { prefix = account_prefix; secret = random 32 }
let fresh_device random = { prefix = device_prefix; secret = random 32 }
let secret t = t.secret
let to_string t = t.prefix ^ Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet t.secret

let read prefix text =
  match String.starts_with ~prefix text with
  | false -> None
  | true ->
      Option.bind
        (Result.to_option
           (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet (String.sub text (String.length prefix) (String.length text - String.length prefix))))
        (fun secret -> match String.length secret with 32 -> Some { prefix; secret } | _ -> None)

let account_of_string text = read account_prefix text
let device_of_string text = read device_prefix text
let authorization t = "Bearer " ^ to_string t

let of_authorization header =
  match String.split_on_char ' ' (String.trim header) with
  | [ scheme; token ] when String.lowercase_ascii scheme = "bearer" -> (
      match account_of_string token with
      | Some session -> Some (Account session)
      | None -> Option.map (fun session -> Device session) (device_of_string token))
  | _ -> None

let to_json t = `String (to_string t)
let account_of_json name json = Decode.parsed name ~expected:"an account session" account_of_string (Decode.string name json)
let device_of_json name json = Decode.parsed name ~expected:"a device session" device_of_string (Decode.string name json)
