open Jsonkit.Primitives

type client = { id : string; secret : string }
type endpoints = { authorize : string; token : string }
type github = { client : client; endpoints : endpoints; api : string }
type oidc = { client : client; endpoints : endpoints; issuer : Openid.Id_token.issuer }
type apple = { id : string; team : string; key_id : string; key : Mirage_crypto_ec.P256.Dsa.priv; endpoints : endpoints; issuer : string }
type company = { domain : Cloud_wire.Domain.t; issuer : string; client : client }
type provider = Github of github | Google of oidc | Microsoft of oidc | Apple of apple
type t = { base : string; providers : provider list; companies : company list; local : Cloud_wire.Pending.local; app : Cloud_wire.Origin.t option; dns : string }

type client_wire = {
  client_id : string;
  client_secret : string;
  authorize_url : string option; [@option]
  token_url : string option; [@option]
  api_url : string option; [@option]
  issuer : string option; [@option]
}
[@@deriving of_json]

type apple_wire = {
  client_id : string;
  team_id : string;
  key_id : string;
  private_key_file : string;
  authorize_url : string option; [@option]
  token_url : string option; [@option]
  issuer : string option; [@option]
}
[@@deriving of_json]

type company_wire = { domain : string; issuer : string; client_id : string; client_secret : string } [@@deriving of_json]

type wire = {
  base_url : string option; [@option]
  github : client_wire option; [@option]
  google : client_wire option; [@option]
  microsoft : client_wire option; [@option]
  apple : apple_wire option; [@option]
  sso : company_wire list option; [@option]
  dns_url : string option; [@option]
}
[@@deriving of_json]

let resolver = "https://cloudflare-dns.com/dns-query"
let bare ~base ~local = { base; providers = []; companies = []; local; app = None; dns = resolver }
let serving t app = { t with app = Some app }

let read ~path ~base ~local =
  let open Result.Syntax in
  let failed why = Error (`Config (path ^ ": " ^ why)) in
  let url what text =
    let loopback = List.exists (fun prefix -> String.starts_with ~prefix text) [ "http://127.0.0.1:"; "http://127.0.0.1/"; "http://localhost:"; "http://localhost/"; "http://[::1]:" ] in
    match String.starts_with ~prefix:"https://" text || loopback with
    | true -> Ok (match String.ends_with ~suffix:"/" text with true -> String.sub text 0 (String.length text - 1) | false -> text)
    | false -> failed (what ^ " is not an https:// URL: " ^ text)
  in
  let given what fallback = Option.fold ~none:(Ok fallback) ~some:(url what) in
  let filled what text = match String.trim text with "" -> failed (what ^ " is empty") | filled -> Ok filled in
  let client name (wire : client_wire) =
    let* id = filled (name ^ ".client_id") wire.client_id in
    let* secret = filled (name ^ ".client_secret") wire.client_secret in
    Ok { id; secret }
  in
  let endpoints name ~authorize ~token (authorize_url, token_url) =
    let* authorize = given (name ^ ".authorize_url") authorize authorize_url in
    let* token = given (name ^ ".token_url") token token_url in
    Ok { authorize; token }
  in
  let optional read = Option.fold ~none:(Ok None) ~some:(fun wire -> Result.map Option.some (read wire)) in
  let* text = match In_channel.with_open_bin path In_channel.input_all with text -> Ok text | exception Sys_error report -> failed report in
  let* wire = Result.map_error (fun (`Derived _) -> `Config (path ^ ": not the shape docs/cloud.md shows")) (Derived.parsed wire_of_json text) in
  let* base = Option.fold ~none:(Ok base) ~some:(url "base_url") wire.base_url in
  let* github =
    optional
      (fun (wire : client_wire) ->
        let* client = client "github" wire in
        let* endpoints =
          endpoints "github" ~authorize:"https://github.com/login/oauth/authorize" ~token:"https://github.com/login/oauth/access_token" (wire.authorize_url, wire.token_url)
        in
        let* api = given "github.api_url" "https://api.github.com" wire.api_url in
        Ok (Github { client; endpoints; api }))
      wire.github
  in
  let* google =
    optional
      (fun (wire : client_wire) ->
        let* client = client "google" wire in
        let* endpoints =
          endpoints "google" ~authorize:"https://accounts.google.com/o/oauth2/v2/auth" ~token:"https://oauth2.googleapis.com/token" (wire.authorize_url, wire.token_url)
        in
        let* issuer = Option.fold ~none:(Ok (Openid.Id_token.Exactly [ "https://accounts.google.com"; "accounts.google.com" ])) ~some:(fun issuer -> Result.map (fun issuer -> Openid.Id_token.Exactly [ issuer ]) (url "google.issuer" issuer)) wire.issuer in
        Ok (Google { client; endpoints; issuer }))
      wire.google
  in
  let* microsoft =
    optional
      (fun (wire : client_wire) ->
        let* client = client "microsoft" wire in
        let* endpoints =
          endpoints "microsoft" ~authorize:"https://login.microsoftonline.com/common/oauth2/v2.0/authorize"
            ~token:"https://login.microsoftonline.com/common/oauth2/v2.0/token" (wire.authorize_url, wire.token_url)
        in
        let template = Option.value ~default:"https://login.microsoftonline.com/{tenantid}/v2.0" wire.issuer in
        let* issuer =
          match Re.split_delim (Re.compile (Re.str "{tenantid}")) template with
          | [ before; after ] -> Result.map (fun _ -> Openid.Id_token.Per_tenant { before; after }) (url "microsoft.issuer" template)
          | _ -> failed "microsoft.issuer has no {tenantid} in it"
        in
        Ok (Microsoft { client; endpoints; issuer }))
      wire.microsoft
  in
  let* apple =
    optional
      (fun (wire : apple_wire) ->
        let* id = filled "apple.client_id" wire.client_id in
        let* team = filled "apple.team_id" wire.team_id in
        let* key_id = filled "apple.key_id" wire.key_id in
        let* pem = match In_channel.with_open_bin wire.private_key_file In_channel.input_all with pem -> Ok pem | exception Sys_error report -> failed report in
        let* key = Option.fold ~none:(failed "apple.private_key_file holds no P-256 key in PKCS #8 PEM") ~some:Result.ok (Openid.P8.of_pem pem) in
        let* endpoints = endpoints "apple" ~authorize:"https://appleid.apple.com/auth/authorize" ~token:"https://appleid.apple.com/auth/token" (wire.authorize_url, wire.token_url) in
        let* issuer = given "apple.issuer" "https://appleid.apple.com" wire.issuer in
        Ok (Apple { id; team; key_id; key; endpoints; issuer }))
      wire.apple
  in
  let* companies =
    List.fold_right
      (fun (wire : company_wire) rest ->
        let* rest = rest in
        let* domain =
          Option.fold ~none:(failed ("sso domain " ^ wire.domain ^ " is not a domain")) ~some:Result.ok (Cloud_wire.Domain.of_string wire.domain)
        in
        let* issuer = url ("sso " ^ Cloud_wire.Domain.to_string domain ^ " issuer") wire.issuer in
        let* client = client ("sso " ^ Cloud_wire.Domain.to_string domain) { client_id = wire.client_id; client_secret = wire.client_secret; authorize_url = None; token_url = None; api_url = None; issuer = None } in
        Ok ({ domain; issuer; client } :: rest))
      (Option.value ~default:[] wire.sso) (Ok [])
  in
  let* dns = given "dns_url" resolver wire.dns_url in
  Ok { base; providers = List.filter_map Fun.id [ github; google; apple; microsoft ]; companies; local; app = None; dns }

let named = function Github _ -> Cloud_wire.Provider.Github | Google _ -> Google | Microsoft _ -> Microsoft | Apple _ -> Apple
let provider (t : t) wanted = List.find_opt (fun provider -> named provider = wanted) t.providers
let company (t : t) email = List.find_opt (fun (company : company) -> Cloud_wire.Domain.equal company.domain (Cloud_wire.Email.domain email)) t.companies

let offer (t : t) =
  {
    Cloud_wire.Pending.providers = List.map named t.providers;
    at_work = (match t.companies with [] -> No_sso | _ :: _ -> Sso_offered);
    local = t.local;
  }

let callback (t : t) = function
  | Cloud_wire.Pending.With provider -> t.base ^ "/sign-in/callback/" ^ Cloud_wire.Provider.to_string provider
  | At_work _ -> t.base ^ "/sign-in/callback/sso"
