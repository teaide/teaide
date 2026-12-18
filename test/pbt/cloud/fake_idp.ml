open Jsonkit.Primitives
open Lwt.Syntax

type person = { user : int; login : string; name : string; subject : string; email : string; tenant : string; object_id : string; access : string }
type t = { config : Cloud_server.Config.t; routes : Dream.handler; key_file : string }

(** What the fake provider remembers of one code it handed out. *)
type issued = { client : string; redirect : string; challenge : string; nonce : string option; provider : string }

type grant = { code : string; state : string } [@@deriving to_json]
type tokens = { access_token : string; id_token : string option [@option] } [@@deriving to_json]
type refusal = { error : string } [@@deriving to_json]
type github_user = { id : int; login : string; name : string } [@@deriving to_json]
type discovery = { issuer : string; authorization_endpoint : string; token_endpoint : string } [@@deriving to_json]

type id_claims = {
  iss : string;
  sub : string;
  aud : string;
  exp : int;
  iat : int;
  nonce : string;
  email : string;
  name : string option; [@option]
  tid : string option; [@option]
  oid : string option; [@option]
}
[@@deriving to_json]

type apple_secret = { iss : string; sub : string; aud : string } [@@deriving of_json]

let make ~scratch ~base ~fake ~secret ~person =
  let generated () =
    let rec tried () = match Mirage_crypto_ec.P256.Dsa.priv_of_octets (Cloud_seal.Entropy.octets 32) with Ok key -> key | Error _ -> tried () in
    let key = tried () in
    (key, Mirage_crypto_ec.P256.Dsa.pub_of_priv key)
  in
  let apple_key, apple_public = generated () in
  let provider_key, _ = generated () in
  let key_file = Filename.concat scratch "AuthKey_KEY1.p8" in
  Out_channel.with_open_bin key_file (fun channel -> output_string channel (Openid.P8.to_pem apple_key));
  let config_file = Filename.concat scratch "cloud.json" in
  let client name =
    Printf.sprintf {|{"client_id": "%s-id", "client_secret": "%s", "authorize_url": "%s/%s/authorize", "token_url": "%s/%s/token"|} name (secret name) fake name fake name
  in
  Out_channel.with_open_bin config_file (fun channel ->
      output_string channel
        (String.concat "\n"
           [
             "{";
             Printf.sprintf {|  "github": %s, "api_url": "%s/github"},|} (client "github") fake;
             Printf.sprintf {|  "google": %s, "issuer": "%s/google"},|} (client "google") fake;
             Printf.sprintf {|  "microsoft": %s, "issuer": "%s/{tenantid}/v2.0"},|} (client "microsoft") fake;
             Printf.sprintf
               {|  "apple": {"client_id": "apple-id", "team_id": "TEAM1", "key_id": "KEY1", "private_key_file": "%s", "authorize_url": "%s/apple/authorize", "token_url": "%s/apple/token", "issuer": "%s/apple"},|}
               key_file fake fake fake;
             Printf.sprintf {|  "sso": [{"domain": "acme.test", "issuer": "%s/acme", "client_id": "acme-id", "client_secret": "%s"}]|} fake (secret "acme");
             "}";
           ]));
  let config = Result.get_ok (Cloud_server.Config.read ~path:config_file ~base ~local:No_local) in
  let issued = Hashtbl.create 8 in
  let fresh () = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (Cloud_seal.Entropy.octets 16)))) in
  let json value = Dream.json (Yojson.Basic.to_string value) in
  let refuse error = Dream.json ~status:`Bad_Request (Yojson.Basic.to_string (refusal_to_json { error })) in
  let authorize request =
    let query name = Option.value ~default:"" (Dream.query request name) in
    let code = fresh () in
    Hashtbl.replace issued code
      { client = query "client_id"; redirect = query "redirect_uri"; challenge = query "code_challenge"; nonce = Dream.query request "nonce"; provider = Dream.param request "provider" };
    json (grant_to_json { code; state = query "state" })
  in
  let token request =
    let* form = Dream.form ~csrf:false request in
    let fields = match form with `Ok fields -> fields | _ -> [] in
    let field name = Option.value ~default:"" (List.assoc_opt name fields) in
    let provider = Dream.param request "provider" in
    let now = int_of_float (Unix.gettimeofday ()) in
    let secret_holds (found : issued) =
      match provider with
      | "apple" ->
          Result.fold ~error:(fun _ -> false)
            ~ok:(fun (secret : apple_secret) -> String.equal secret.iss "TEAM1" && String.equal secret.sub found.client && String.equal secret.aud (fake ^ "/apple"))
            (Result.bind (Openid.Jwt.decode (field "client_secret")) (fun jwt ->
                 Result.bind (Openid.Jwt.es256_verified apple_public jwt) (fun jwt -> Derived.read apple_secret_of_json (Openid.Jwt.claims jwt))))
      | _ -> String.equal (field "client_secret") (secret provider)
    in
    match Hashtbl.find_opt issued (field "code") with
    | None -> refuse "invalid_grant"
    | Some found -> (
        Hashtbl.remove issued (field "code");
        match
          ( String.equal found.provider provider && String.equal (field "client_id") found.client && String.equal (field "redirect_uri") found.redirect,
            secret_holds found,
            Openid.Pkce.answers ~challenge:found.challenge (field "code_verifier") )
        with
        | false, _, _ -> refuse "invalid_grant"
        | true, false, _ -> refuse "invalid_client"
        | true, true, None -> refuse "invalid_grant"
        | true, true, Some _ -> (
            let signed_in = person provider in
            let claims ~iss ?name ?tid ?oid () =
              (id_claims_to_json
                 { iss; sub = signed_in.subject; aud = found.client; exp = now + 600; iat = now; nonce = Option.value ~default:"" found.nonce; email = signed_in.email; name; tid; oid }
                :> Yojson.Safe.t)
            in
            let signed = Openid.Jwt.hs256 ~secret:(secret provider) in
            match provider with
            | "github" -> json (tokens_to_json { access_token = signed_in.access; id_token = None })
            | "google" -> json (tokens_to_json { access_token = signed_in.access; id_token = Some (signed (claims ~iss:(fake ^ "/google") ~name:signed_in.name ())) })
            | "microsoft" ->
                json
                  (tokens_to_json
                     {
                       access_token = signed_in.access;
                       id_token =
                         Some (signed (claims ~iss:(fake ^ "/" ^ signed_in.tenant ^ "/v2.0") ~tid:signed_in.tenant ~oid:signed_in.object_id ~name:signed_in.name ()));
                     })
            | "apple" ->
                json (tokens_to_json { access_token = signed_in.access; id_token = Some (Openid.Jwt.es256 provider_key ~kid:"apple" (claims ~iss:(fake ^ "/apple") ())) })
            | _ -> json (tokens_to_json { access_token = signed_in.access; id_token = Some (signed (claims ~iss:(fake ^ "/acme") ~name:signed_in.name ())) })))
  in
  let routes =
    Dream.router
      [
        Dream.get "/:provider/authorize" authorize;
        Dream.post "/:provider/token" token;
        Dream.get "/github/user" (fun request ->
            let signed_in = person "github" in
            match Dream.header request "Authorization" with
            | Some bearer when String.equal bearer ("Bearer " ^ signed_in.access) ->
                json (github_user_to_json { id = signed_in.user; login = signed_in.login; name = signed_in.name })
            | _ -> Dream.json ~status:`Unauthorized "{}");
        Dream.get "/acme/.well-known/openid-configuration" (fun _ ->
            json (discovery_to_json { issuer = fake ^ "/acme"; authorization_endpoint = fake ^ "/acme/authorize"; token_endpoint = fake ^ "/acme/token" }));
      ]
  in
  { config; routes; key_file }
