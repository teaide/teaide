open Jsonkit.Primitives

type challenge = { metadata : string option; [@key "resource_metadata"] scope : string option } [@@deriving to_json]
type client = Registered | Configured of { id : string; secret : string option }

type discovery = {
  resource : string;
  issuer : string;
  authorization : string;
  token : string;
  registration : string option;
  scope : string option;
}

(** The client an authorization runs as, once it is known to the server. *)
type registration = { id : string; secret : string option }

type flow = {
  discovery : discovery;
  registration : registration;
  redirect : string;
  verifier : string;
  state : string;
  url : string;
}

(** What a redirect brought back. *)
type outcome =
  | Code of string
  | Refusal of string  (** An OAuth error code. *)
  | Elsewhere of string  (** A code from this other issuer. *)

type answer = { flow : flow; outcome : outcome }

type grant = {
  access : string;
  refresh : string option;
  expires : float option;  (** When the access token stops working, in Unix time. *)
  registration : registration;
  endpoint : string;  (** The token endpoint. *)
  resource : string;
}

type error =
  | No_server of string [@name "no_server"]
  | No_pkce of string [@name "no_pkce"]
  | No_client of string [@name "no_client"]
  | Refused of { endpoint : string; status : int; code : string option } [@name "refused"]
  | Malformed of string [@name "malformed"]
  | Denied of string [@name "denied"]
  | Wrong_issuer of string [@name "wrong_issuer"]
[@@deriving to_json] [@@compact_variants]

(** What the servers of a login answer, read for what fits. *)
module Theirs = struct
  open Derived.Lenient

  (** A protected resource's metadata. *)
  type protected = {
    authorization_servers : string list option; [@option]
    scopes_supported : string list option; [@option]
    resource : string option; [@option]
  }
  [@@deriving of_json]

  (** An authorization server's metadata. *)
  type server = {
    authorization_endpoint : string option; [@option]
    token_endpoint : string option; [@option]
    issuer : string option; [@option]
    registration_endpoint : string option; [@option]
    code_challenge_methods_supported : string list option; [@option]
  }
  [@@deriving of_json]

  (** A client the server registered. *)
  type registered = { client_id : string option; [@option] client_secret : string option [@option] } [@@deriving of_json]

  (** A refusal's OAuth error code. *)
  type refused = { error : string option [@option] } [@@deriving of_json]

  (** Seconds, as a number or as a text. *)
  type seconds = Number of int | Text of string

  let seconds_of_json json = match json with `Int seconds -> Number seconds | `String seconds -> Text seconds | _ -> Jsonkit.of_json_error ~json "expected seconds"

  (** The tokens a token endpoint gives. *)
  type tokens = { access_token : string option; [@option] refresh_token : string option; [@option] expires_in : seconds option [@option] } [@@deriving of_json]

  (** A grant as the Keychain keeps it. *)
  type kept = {
    access_token : string;
    token_endpoint : string;
    resource : string;
    client_id : string;
    refresh_token : string option; [@option] [@drop_default]
    client_secret : string option; [@option] [@drop_default]
    expires_at : float option; [@option] [@drop_default]
  }
  [@@deriving json]
end

(** What TeaIDE asks a server to register it as. *)
type registering = {
  client_name : string;
  redirect_uris : string list;
  grant_types : string list;
  response_types : string list;
  token_endpoint_auth_method : string;
  scope : string option; [@option] [@drop_default]
}
[@@deriving to_json]


let challenge header =
  let params text =
    let n = String.length text in
    let rec go i acc =
      match String.index_from_opt text i '=' with
      | None -> acc
      | Some equals ->
          let rec back j = if j > i && text.[j - 1] <> ' ' && text.[j - 1] <> ',' then back (j - 1) else j in
          let key = String.lowercase_ascii (String.sub text (back equals) (equals - back equals)) in
          if equals + 1 < n && text.[equals + 1] = '"' then
            let rec close j = if j >= n then n else if text.[j] = '"' && text.[j - 1] <> '\\' then j else close (j + 1) in
            let ending = close (equals + 2) in
            go (min n (ending + 1)) ((key, String.sub text (equals + 2) (ending - equals - 2)) :: acc)
          else
            let rec stop j = if j < n && text.[j] <> ',' && text.[j] <> ' ' then stop (j + 1) else j in
            let ending = stop (equals + 1) in
            go ending ((key, String.sub text (equals + 1) (ending - equals - 1)) :: acc)
    in
    go 0 []
  in
  let found = Option.fold ~none:[] ~some:params header in
  { metadata = List.find_map (function "resource_metadata", value -> Some value | _ -> None) found; scope = List.find_map (function "scope", value -> Some value | _ -> None) found }

let discover ~resource (challenge : challenge) =
  let split url =
    let n = String.length url in
    let rec scheme i = if i + 3 > n then 0 else if String.sub url i 3 = "://" then i + 3 else scheme (i + 1) in
    let start = Option.value ~default:n (String.index_from_opt url (scheme 0) '/') in
    let rec ending j = if j < n && url.[j] <> '?' && url.[j] <> '#' then ending (j + 1) else j in
    let path = String.sub url start (ending start - start) in
    (String.sub url 0 start, if String.ends_with ~suffix:"/" path then String.sub path 0 (String.length path - 1) else path)
  in
  let fetched of_json url =
    Lwt.map
      (function Ok { Http.status = Named Success; body; _ } -> Result.to_option (Derived.parsed of_json body) | Ok _ | Error _ -> None)
      (Http.request ~headers:[ "Accept: application/json"; "MCP-Protocol-Version: 2025-06-18" ] Api.Get url)
  in
  let rec first of_json = function
    | [] -> Lwt.return_none
    | url :: rest -> Lwt.bind (fetched of_json url) (function None -> first of_json rest | Some json -> Lwt.return_some (url, json))
  in
  let origin, path = split resource in
  Lwt.bind
    (first Theirs.protected_of_json
       (Option.to_list challenge.metadata
       @ (match path with "" -> [] | path -> [ origin ^ "/.well-known/oauth-protected-resource" ^ path ])
       @ [ origin ^ "/.well-known/oauth-protected-resource" ]))
    (fun protected ->
      let described = Option.map snd protected in
      let issuer =
        Option.value ~default:origin
          (Option.bind described (fun (described : Theirs.protected) -> Option.bind described.authorization_servers (fun servers -> List.nth_opt servers 0)))
      in
      let issuer_origin, issuer_path = split issuer in
      let issuer = issuer_origin ^ issuer_path in
      let scope =
        Option.fold
          ~none:
            (Option.bind described (fun (described : Theirs.protected) ->
                 match described.scopes_supported with Some (_ :: _ as scopes) -> Some (String.concat " " scopes) | Some [] | None -> None))
          ~some:Option.some challenge.scope
      in
      let resource = Option.value ~default:resource (Option.bind described (fun (described : Theirs.protected) -> described.resource)) in
      Lwt.map
        (fun server ->
          match (described, server) with
          | _, Some (url, (meta : Theirs.server)) -> (
              match (meta.authorization_endpoint, meta.token_endpoint, meta.code_challenge_methods_supported) with
              | Some _, Some _, Some methods when not (List.mem "S256" methods) -> Error (`Oauth (No_pkce issuer))
              | Some authorization, Some token, _ ->
                  Ok { resource; issuer = Option.value ~default:issuer meta.issuer; authorization; token; registration = meta.registration_endpoint; scope }
              | _ -> Error (`Oauth (Malformed url)))
          | None, None ->
              Ok
                {
                  resource;
                  issuer;
                  authorization = issuer ^ "/authorize";
                  token = issuer ^ "/token";
                  registration = Some (issuer ^ "/register");
                  scope;
                }
          | Some _, None -> Error (`Oauth (No_server issuer)))
        (first Theirs.server_of_json
           (match issuer_path with
           | "" -> [ issuer_origin ^ "/.well-known/oauth-authorization-server"; issuer_origin ^ "/.well-known/openid-configuration" ]
           | path ->
               [
                 issuer_origin ^ "/.well-known/oauth-authorization-server" ^ path;
                 issuer_origin ^ "/.well-known/openid-configuration" ^ path;
                 issuer ^ "/.well-known/openid-configuration";
               ])))

let refusal endpoint (response : Http.response) =
  `Oauth (Refused { endpoint; status = Status.code response.status; code = Option.bind (Result.to_option (Derived.parsed Theirs.refused_of_json response.body)) (fun refused -> refused.error) })

let authorize (discovery : discovery) client ~redirect =
  let registered =
    match client with
    | Configured { id; secret } -> Lwt.return_ok { id; secret }
    | Registered ->
        Option.fold
          ~none:(Lwt.return_error (`Oauth (No_client discovery.issuer)))
          ~some:(fun endpoint ->
            Lwt.map
              (Fun.flip Result.bind (fun (response : Http.response) ->
                   match (response.status, Derived.parsed Theirs.registered_of_json response.body) with
                   | Named (Success | Created), Ok json ->
                       Option.fold ~none:(Error (`Oauth (Malformed endpoint))) ~some:(fun id -> Ok { id; secret = json.client_secret }) json.client_id
                   | Named (Success | Created), Error _ -> Error (`Oauth (Malformed endpoint))
                   | _ -> Error (refusal endpoint response)))
              (Http.request
                 ~headers:[ "Content-Type: application/json"; "Accept: application/json" ]
                 ~body:
                   (Yojson.Basic.to_string
                      (registering_to_json
                         {
                           client_name = "TeaIDE";
                           redirect_uris = [ redirect ];
                           grant_types = [ "authorization_code"; "refresh_token" ];
                           response_types = [ "code" ];
                           token_endpoint_auth_method = "none";
                           scope = discovery.scope;
                         }))
                 Api.Post endpoint))
          discovery.registration
  in
  Lwt_result.map
    (fun registration ->
      let unpadded text = Base64.encode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet text in
      let random size =
        unpadded (In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel size)))
      in
      let verifier = random 32 and state = random 16 in
      {
        discovery;
        registration;
        redirect;
        verifier;
        state;
        url =
          discovery.authorization
          ^ (if String.contains discovery.authorization '?' then "&" else "?")
          ^ Http.form
              ([
                 ("response_type", "code");
                 ("client_id", registration.id);
                 ("redirect_uri", redirect);
                 ("code_challenge", unpadded Digestif.SHA256.(to_raw_string (digest_string verifier)));
                 ("code_challenge_method", "S256");
                 ("state", state);
                 ("resource", discovery.resource);
               ]
              @ Option.fold ~none:[] ~some:(fun scope -> [ ("scope", scope) ]) discovery.scope);
      })
    registered

let url flow = flow.url

let answered flow query =
  let decoded text =
    let n = String.length text and buffer = Buffer.create (String.length text) in
    let rec go i =
      if i < n then
        match text.[i] with
        | '+' ->
            Buffer.add_char buffer ' ';
            go (i + 1)
        | '%' when i + 2 < n -> (
            match int_of_string_opt ("0x" ^ String.sub text (i + 1) 2) with
            | Some code ->
                Buffer.add_char buffer (Char.chr code);
                go (i + 3)
            | None ->
                Buffer.add_char buffer '%';
                go (i + 1))
        | c ->
            Buffer.add_char buffer c;
            go (i + 1)
    in
    go 0;
    Buffer.contents buffer
  in
  let field key = Option.map decoded (List.assoc_opt key query) in
  Option.bind (field "state") (fun state ->
      match Eqaf.equal state flow.state with
      | false -> None
      | true ->
          Some
            {
              flow;
              outcome =
                (match (field "error", field "iss", field "code") with
                | Some code, _, _ -> Refusal code
                | None, Some issuer, _ when issuer <> flow.discovery.issuer -> Elsewhere issuer
                | None, _, Some code -> Code code
                | None, _, None -> Refusal "no_code");
            })

let exchanged ~endpoint ~resource registration fields kept =
  Lwt.map
    (Fun.flip Result.bind (fun (response : Http.response) ->
         match (response.status, Derived.parsed Theirs.tokens_of_json response.body) with
         | Named Success, Ok json ->
             Option.fold ~none:(Error (`Oauth (Malformed endpoint)))
               ~some:(fun access ->
                 Ok
                   {
                     access;
                     refresh = Option.fold ~none:kept ~some:Option.some json.refresh_token;
                     expires =
                       Option.map
                         (fun seconds -> Unix.gettimeofday () +. Float.of_int seconds)
                         (Option.bind json.expires_in (function Number seconds -> Some seconds | Text seconds -> int_of_string_opt seconds));
                     registration;
                     endpoint;
                     resource;
                   })
               json.access_token
         | Named Success, Error _ -> Error (`Oauth (Malformed endpoint))
         | _ -> Error (refusal endpoint response)))
    (Http.request
       ~headers:[ "Content-Type: application/x-www-form-urlencoded"; "Accept: application/json" ]
       ~body:
         (Http.form
            (fields
            @ [ ("client_id", registration.id); ("resource", resource) ]
            @ Option.fold ~none:[] ~some:(fun secret -> [ ("client_secret", secret) ]) registration.secret))
       Api.Post endpoint)

let finish { flow; outcome } =
  match outcome with
  | Refusal code -> Lwt.return_error (`Oauth (Denied code))
  | Elsewhere issuer -> Lwt.return_error (`Oauth (Wrong_issuer issuer))
  | Code code ->
      exchanged ~endpoint:flow.discovery.token ~resource:flow.discovery.resource flow.registration
        [
          ("grant_type", "authorization_code");
          ("code", code);
          ("redirect_uri", flow.redirect);
          ("code_verifier", flow.verifier);
        ]
        None

let access ~now grant =
  Option.fold ~none:(Some grant.access)
    ~some:(fun expires -> if now < expires -. 30. then Some grant.access else None)
    grant.expires

let refreshed grant =
  Option.map
    (fun refresh ->
      exchanged ~endpoint:grant.endpoint ~resource:grant.resource grant.registration
        [ ("grant_type", "refresh_token"); ("refresh_token", refresh) ]
        (Some refresh))
    grant.refresh

let json_of_grant grant =
  (Theirs.kept_to_json
     {
       access_token = grant.access;
       token_endpoint = grant.endpoint;
       resource = grant.resource;
       client_id = grant.registration.id;
       refresh_token = grant.refresh;
       client_secret = grant.registration.secret;
       expires_at = grant.expires;
     }
    :> Yojson.Safe.t)

let grant_of_json json =
  Result.to_option
    (Result.map
       (fun (kept : Theirs.kept) ->
         {
           access = kept.access_token;
           refresh = kept.refresh_token;
           expires = kept.expires_at;
           registration = { id = kept.client_id; secret = kept.client_secret };
           endpoint = kept.token_endpoint;
           resource = kept.resource;
         })
       (Derived.read Theirs.kept_of_json json))

(** What a login found, as [teaide probe] shows it. *)
type found = {
  resource : string;
  issuer : string;
  authorization_endpoint : string;
  token_endpoint : string;
  registration_endpoint : string option; [@option]
  scope : string option; [@option]
}
[@@deriving to_json]

let json_of_discovery (discovery : discovery) =
  (found_to_json
     {
       resource = discovery.resource;
       issuer = discovery.issuer;
       authorization_endpoint = discovery.authorization;
       token_endpoint = discovery.token;
       registration_endpoint = discovery.registration;
       scope = discovery.scope;
     }
    :> Yojson.Safe.t)
