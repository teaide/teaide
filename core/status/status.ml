type named =
  | Switching_protocols [@value 101] [@rename "Switching Protocols"]
  | Success [@value 200] [@rename "OK"]
  | Created [@value 201] [@rename "Created"]
  | Accepted [@value 202] [@rename "Accepted"]
  | No_content [@value 204] [@rename "No Content"]
  | Partial_content [@value 206] [@rename "Partial Content"]
  | Found [@value 302] [@rename "Found"]
  | Not_modified [@value 304] [@rename "Not Modified"]
  | Bad_request [@value 400] [@rename "Bad Request"]
  | Unauthorized [@value 401] [@rename "Unauthorized"]
  | Forbidden [@value 403] [@rename "Forbidden"]
  | Not_found [@value 404] [@rename "Not Found"]
  | Method_not_allowed [@value 405] [@rename "Method Not Allowed"]
  | Gone [@value 410] [@rename "Gone"]
  | Misdirected [@value 421] [@rename "Misdirected Request"]
  | Too_many_requests [@value 429] [@rename "Too Many Requests"]
  | Internal_error [@value 500] [@rename "Internal Server Error"]
  | Bad_gateway [@value 502] [@rename "Bad Gateway"]
  | Unavailable [@value 503] [@rename "Service Unavailable"]
[@@deriving enum, to_string]

type kind = Informational | Successful | Redirection | Client_error | Server_error | Nonstandard
type t = Named of named | Unnamed of int

let of_code code = Option.fold ~none:(Unnamed code) ~some:(fun named -> Named named) (named_of_enum code)
let of_named named = Named named
let of_line line = match String.split_on_char ' ' (String.trim line) with _ :: code :: _ -> Option.map of_code (int_of_string_opt code) | _ -> None
let code = function Named named -> named_to_enum named | Unnamed code -> code

let kind status =
  match code status / 100 with
  | 1 -> Informational
  | 2 -> Successful
  | 3 -> Redirection
  | 4 -> Client_error
  | 5 -> Server_error
  | _ -> Nonstandard

let line named = string_of_int (named_to_enum named) ^ " " ^ string_of_named named
