type t = With of Provider.t | At_work | Local

let to_string = function With provider -> Provider.to_string provider | At_work -> "sso" | Local -> "local"

let of_string = function
  | "sso" -> Some At_work
  | "local" -> Some Local
  | text -> Option.map (fun provider -> With provider) (Provider.of_string text)

let label = function With provider -> Provider.label provider | At_work -> "SSO" | Local -> "a local sign-in"
