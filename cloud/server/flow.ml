open Jsonkit.Primitives
open Derived.Lenient

type target = Provider of Config.provider | Company of Config.company
type identified = { identity : Cloud_wire.Identity.t; name : Cloud_wire.Name.t; mail : Mail.t option }

type token_answer = {
  access_token : string option; [@option]
  id_token : string option; [@option]
  error : string option; [@option]
  error_description : string option; [@option]
}
[@@deriving of_json]

type github_user = { id : int option; [@option] login : string option; [@option] name : string option [@option] } [@@deriving of_json]
type apple_name = { firstName : string option; [@option] lastName : string option [@option] } [@@deriving of_json]
type apple_user = { name : apple_name option [@option] } [@@deriving of_json]

type apple_secret = { iss : string; iat : int; exp : int; aud : string; sub : string } [@@deriving to_json]

let target (config : Config.t) way =
  match way with
  | Cloud_wire.Pending.With provider ->
      Option.fold ~none:(Error (`Problem (Cloud_wire.Problem.Provider_off provider))) ~some:(fun found -> Ok (Provider found)) (Config.provider config provider)
  | At_work email ->
      Option.fold ~none:(Error (`Problem (Cloud_wire.Problem.No_sso (Cloud_wire.Domain.to_string (Cloud_wire.Email.domain email))))) ~some:(fun found -> Ok (Company found)) (Config.company config email)

let discovered issuer =
  Lwt.map
    (function
      | Ok ({ status = Named Success; body; _ } : Openid.Fetch.response) ->
          Option.fold ~none:(Error ("the discovery document of " ^ issuer ^ " does not read")) ~some:Result.ok (Openid.Discovery.of_body body)
      | Ok { status; _ } -> Error (Printf.sprintf "%s answered its discovery with status %d" issuer (Status.code status))
      | Error (`Fetch report) -> Error (issuer ^ ": " ^ report))
    (Openid.Fetch.fetch (Get { url = Openid.Discovery.url ~issuer; headers = [ "Accept: application/json" ] }))

let authorize config ~hint way target (sent : Sign_ins.sent) =
  let with_query url pairs = url ^ (match String.contains url '?' with true -> "&" | false -> "?") ^ Openid.Fetch.form pairs in
  let redirect = Config.callback config way in
  let pkce = [ ("code_challenge", Openid.Pkce.challenge sent.pkce); ("code_challenge_method", "S256") ] in
  let oidc url (client : Config.client) extra =
    with_query url
      ([ ("response_type", "code"); ("client_id", client.id); ("redirect_uri", redirect); ("scope", "openid email profile"); ("state", sent.state); ("nonce", sent.nonce) ]
      @ pkce @ extra)
  in
  let hinted = Option.fold hint ~none:[] ~some:(fun email -> [ ("login_hint", Cloud_wire.Email.to_string email) ]) in
  match target with
  | Provider (Github { client; endpoints; _ }) ->
      Lwt.return_ok
        (with_query endpoints.authorize
           ([ ("client_id", client.id); ("redirect_uri", redirect); ("scope", "read:user user:email"); ("state", sent.state); ("allow_signup", "true") ] @ pkce))
  | Provider (Google { client; endpoints; _ }) ->
      Lwt.return_ok
        (oidc endpoints.authorize client
           ((("prompt", "select_account") :: hinted) @ Option.fold hint ~none:[] ~some:(fun email -> [ ("hd", Cloud_wire.Domain.to_string (Cloud_wire.Email.domain email)) ])))
  | Provider (Microsoft { client; endpoints; _ }) -> Lwt.return_ok (oidc endpoints.authorize client (("prompt", "select_account") :: hinted))
  | Provider (Apple apple) ->
      Lwt.return_ok
        (with_query apple.endpoints.authorize
           ([ ("response_type", "code"); ("response_mode", "form_post"); ("client_id", apple.id); ("redirect_uri", redirect); ("scope", "name email"); ("state", sent.state); ("nonce", sent.nonce) ]
           @ pkce))
  | Company company -> Lwt_result.map (fun (found : Openid.Discovery.t) -> oidc found.authorization company.client []) (discovered company.issuer)

let identify config way target (sent : Sign_ins.sent) ~code ~apple_user ~now =
  let named text =
    let trimmed = String.trim text in
    let rec cut at = match at <= 64 && (at = String.length trimmed || Char.code trimmed.[at] land 0xc0 <> 0x80) with true -> at | false -> cut (at - 1) in
    Cloud_wire.Name.of_string (String.sub trimmed 0 (cut (min 64 (String.length trimmed))))
  in
  let open Lwt_result.Syntax in
  let redirect = Config.callback config way in
  let traded url form =
    Lwt.map
      (function
        | Ok ({ status; body; _ } : Openid.Fetch.response) -> (
            match (status, Derived.parsed token_answer_of_json body) with
            | Named Success, Ok ({ error = None; _ } as answer) -> Ok answer
            | _, Ok { error = Some error; error_description; _ } -> Error ("the provider refused the code: " ^ error ^ Option.fold ~none:"" ~some:(fun said -> " (" ^ said ^ ")") error_description)
            | _, (Ok _ | Error _) -> Error (Printf.sprintf "the token endpoint answered status %d" (Status.code status)))
        | Error (`Fetch report) -> Error report)
      (Openid.Fetch.fetch (Post { url; headers = [ "Accept: application/json" ]; form }))
  in
  let form (client_id, client_secret) =
    [ ("grant_type", "authorization_code"); ("code", code); ("redirect_uri", redirect); ("client_id", client_id); ("client_secret", client_secret); ("code_verifier", Openid.Pkce.verifier sent.pkce) ]
  in
  let verified ~issuer ~audience ~secret answer =
    match answer.id_token with
    | None -> Error "the provider sent no ID token"
    | Some token ->
        Result.map_error
          (fun (`Id_token (error : Openid.Id_token.error)) ->
            "the ID token did not verify: "
            ^
            match error with
            | Malformed -> "malformed"
            | Unsigned -> "unsigned"
            | Wrong_algorithm alg -> "algorithm " ^ alg
            | Bad_signature -> "bad signature"
            | Wrong_issuer issuer -> "issuer " ^ issuer
            | Wrong_audience -> "another audience"
            | Expired -> "expired"
            | Wrong_nonce -> "another nonce"
            | No_subject -> "no subject")
          (Openid.Id_token.verify { trust = Token_endpoint { secret }; issuer; audience; nonce = sent.nonce; now } token)
  in
  let subject text = Option.to_result ~none:"the provider's subject is not one TeaIDE keeps" (Cloud_wire.Identity.Subject.of_string text) in
  let fallback = Option.get (Cloud_wire.Name.of_string "TeaIDE user") in
  let mailed voucher given = Option.map (fun email -> { Mail.email; voucher }) (Option.bind given Cloud_wire.Email.of_string) in
  let name_of candidates = Option.value ~default:fallback (List.find_map (fun candidate -> Option.bind candidate named) candidates) in
  match target with
  | Provider (Github { client; endpoints; api }) ->
      let* answer = traded endpoints.token (form (client.id, client.secret)) in
      let* token = Lwt.return (Option.to_result ~none:"GitHub sent no access token" answer.access_token) in
      Lwt.map
        (function
          | Ok ({ status = Named Success; body; _ } : Openid.Fetch.response) -> (
              match Derived.parsed github_user_of_json body with
              | Ok { id = Some user; login; name } when user > 0 -> Ok { identity = Cloud_wire.Identity.Github { user }; name = name_of [ name; login ]; mail = None }
              | Ok _ | Error _ -> Error "GitHub's user does not read")
          | Ok { status; _ } -> Error (Printf.sprintf "GitHub answered /user with status %d" (Status.code status))
          | Error (`Fetch report) -> Error report)
        (Openid.Fetch.fetch
           (Get
              {
                url = api ^ "/user";
                headers = [ "Authorization: Bearer " ^ token; "Accept: application/vnd.github+json"; "X-GitHub-Api-Version: 2022-11-28"; "User-Agent: TeaIDE-cloud" ];
              }))
  | Provider (Google { client; endpoints; issuer }) ->
      let* answer = traded endpoints.token (form (client.id, client.secret)) in
      let* claims = Lwt.return (verified ~issuer ~audience:client.id ~secret:(Some client.secret) answer) in
      let* user = Lwt.return (subject claims.subject) in
      Lwt.return_ok
        {
          identity = Cloud_wire.Identity.Google user;
          name = name_of [ claims.name; claims.email ];
          mail = mailed (match (claims.email_verified, claims.hosted) with Verified, Some _ -> Mail.Workspace | (Verified | Unverified | Unsaid), _ -> Nobody) claims.email;
        }
  | Provider (Microsoft { client; endpoints; issuer }) ->
      let* answer = traded endpoints.token (form (client.id, client.secret)) in
      let* claims = Lwt.return (verified ~issuer ~audience:client.id ~secret:(Some client.secret) answer) in
      let* tenant = Lwt.return (subject (Option.value ~default:"" claims.tenant)) in
      let* user = Lwt.return (subject (Option.value ~default:"" claims.object_id)) in
      Lwt.return_ok
        {
          identity = Cloud_wire.Identity.Microsoft { tenant; user };
          name = name_of [ claims.name; claims.email; claims.username ];
          mail = List.find_map (mailed (Mail.Tenant (Cloud_wire.Identity.Subject.to_string tenant))) [ claims.email; claims.username ];
        }
  | Provider (Apple apple) ->
      let secret =
        Openid.Jwt.es256 apple.key ~kid:apple.key_id
          (apple_secret_to_json { iss = apple.team; iat = int_of_float now; exp = int_of_float now + 300; aud = apple.issuer; sub = apple.id } :> Yojson.Safe.t)
      in
      let* answer = traded apple.endpoints.token (form (apple.id, secret)) in
      let* claims = Lwt.return (verified ~issuer:(Exactly [ apple.issuer ]) ~audience:apple.id ~secret:None answer) in
      let* user = Lwt.return (subject claims.subject) in
      let given =
        Option.bind apple_user (fun text ->
            match Derived.parsed apple_user_of_json text with
            | Ok { name = Some { firstName; lastName } } -> (
                match String.trim (String.concat " " (List.filter_map Fun.id [ firstName; lastName ])) with "" -> None | whole -> Some whole)
            | Ok _ | Error _ -> None)
      in
      Lwt.return_ok { identity = Cloud_wire.Identity.Apple user; name = name_of [ given; claims.email ]; mail = mailed Nobody claims.email }
  | Company company ->
      let* found = discovered company.issuer in
      let* answer = traded found.token (form (company.client.id, company.client.secret)) in
      let* claims = Lwt.return (verified ~issuer:(Exactly [ company.issuer; company.issuer ^ "/" ]) ~audience:company.client.id ~secret:(Some company.client.secret) answer) in
      let* issuer = Lwt.return (subject company.issuer) in
      let* user = Lwt.return (subject claims.subject) in
      Lwt.return_ok { identity = Cloud_wire.Identity.Work { issuer; user }; name = name_of [ claims.name; claims.email ]; mail = mailed Own_sign_in claims.email }
