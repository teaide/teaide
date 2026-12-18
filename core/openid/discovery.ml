open Jsonkit.Primitives
open Derived.Lenient

type t = { issuer : string; authorization : string; token : string }

type wire = {
  issuer : string option; [@option]
  authorization_endpoint : string option; [@option]
  token_endpoint : string option; [@option]
}
[@@deriving of_json]

let url ~issuer = (match String.ends_with ~suffix:"/" issuer with true -> String.sub issuer 0 (String.length issuer - 1) | false -> issuer) ^ "/.well-known/openid-configuration"

let of_body body =
  match Derived.parsed wire_of_json body with
  | Ok { issuer = Some issuer; authorization_endpoint = Some authorization; token_endpoint = Some token } -> Some { issuer; authorization; token }
  | Ok _ | Error _ -> None
