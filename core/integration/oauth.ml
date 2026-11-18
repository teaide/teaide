type challenge = { metadata : string option; scope : string option }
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
  | No_server of string
  | No_pkce of string
  | No_client of string
  | Refused of { endpoint : string; status : int; code : string option }
  | Malformed of string
  | Denied of string
  | Wrong_issuer of string

let json_of_error error =
  let tagged tag fields = `Assoc (("error", `String tag) :: fields) in
  match error with
  | No_server issuer -> tagged "no_server" [ ("issuer", `String issuer) ]
  | No_pkce issuer -> tagged "no_pkce" [ ("issuer", `String issuer) ]
  | No_client issuer -> tagged "no_client" [ ("issuer", `String issuer) ]
  | Refused { endpoint; status; code } ->
      tagged "refused"
        [
          ("endpoint", `String endpoint);
          ("status", `Int status);
          ("code", Option.fold ~none:`Null ~some:(fun code -> `String code) code);
        ]
  | Malformed url -> tagged "malformed" [ ("url", `String url) ]
  | Denied code -> tagged "denied" [ ("code", `String code) ]
  | Wrong_issuer issuer -> tagged "wrong_issuer" [ ("issuer", `String issuer) ]

let text key json = match json with `Assoc fields -> Option.bind (List.assoc_opt key fields) (function `String text -> Some text | _ -> None) | _ -> None

let parsed body =
  match Yojson.Safe.from_string body with `Assoc _ as json -> Some json | _ -> None | exception Yojson.Json_error _ -> None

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
  { metadata = List.assoc_opt "resource_metadata" found; scope = List.assoc_opt "scope" found }

let discover ~resource (challenge : challenge) =
  let split url =
    let n = String.length url in
    let rec scheme i = if i + 3 > n then 0 else if String.sub url i 3 = "://" then i + 3 else scheme (i + 1) in
    let start = Option.value ~default:n (String.index_from_opt url (scheme 0) '/') in
    let rec ending j = if j < n && url.[j] <> '?' && url.[j] <> '#' then ending (j + 1) else j in
    let path = String.sub url start (ending start - start) in
    (String.sub url 0 start, if String.ends_with ~suffix:"/" path then String.sub path 0 (String.length path - 1) else path)
  in
  let fetched url =
    Lwt.map
      (function Ok { Http.status = 200; body; _ } -> parsed body | Ok _ | Error _ -> None)
      (Http.request ~headers:[ "Accept: application/json"; "MCP-Protocol-Version: 2025-06-18" ] Api.Get url)
  in
  let rec first = function
    | [] -> Lwt.return_none
    | url :: rest ->
        Lwt.bind (fetched url) (fun found ->
            Option.fold ~none:(first rest) ~some:(fun json -> Lwt.return_some (url, json)) found)
  in
  let origin, path = split resource in
  Lwt.bind
    (first
       (Option.to_list challenge.metadata
       @ (match path with "" -> [] | path -> [ origin ^ "/.well-known/oauth-protected-resource" ^ path ])
       @ [ origin ^ "/.well-known/oauth-protected-resource" ]))
    (fun protected ->
      let described = Option.map snd protected in
      let issuer =
        Option.value ~default:origin
          (Option.bind described (fun json ->
               match Yojson.Safe.Util.member "authorization_servers" json with `List (`String first :: _) -> Some first | _ -> None))
      in
      let issuer_origin, issuer_path = split issuer in
      let issuer = issuer_origin ^ issuer_path in
      let scope =
        Option.fold
          ~none:
            (Option.bind described (fun json ->
                 match Yojson.Safe.Util.member "scopes_supported" json with
                 | `List (_ :: _ as scopes) ->
                     Some (String.concat " " (List.filter_map (function `String scope -> Some scope | _ -> None) scopes))
                 | _ -> None))
          ~some:Option.some challenge.scope
      in
      let resource = Option.value ~default:resource (Option.bind described (text "resource")) in
      Lwt.map
        (fun server ->
          match (described, server) with
          | _, Some (url, meta) -> (
              match (text "authorization_endpoint" meta, text "token_endpoint" meta, Yojson.Safe.Util.member "code_challenge_methods_supported" meta) with
              | Some _, Some _, `List methods when not (List.mem (`String "S256") methods) -> Error (`Oauth (No_pkce issuer))
              | Some authorization, Some token, _ ->
                  Ok
                    {
                      resource;
                      issuer = Option.value ~default:issuer (text "issuer" meta);
                      authorization;
                      token;
                      registration = text "registration_endpoint" meta;
                      scope;
                    }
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
        (first
           (match issuer_path with
           | "" -> [ issuer_origin ^ "/.well-known/oauth-authorization-server"; issuer_origin ^ "/.well-known/openid-configuration" ]
           | path ->
               [
                 issuer_origin ^ "/.well-known/oauth-authorization-server" ^ path;
                 issuer_origin ^ "/.well-known/openid-configuration" ^ path;
                 issuer ^ "/.well-known/openid-configuration";
               ])))

let refusal endpoint (response : Http.response) =
  `Oauth (Refused { endpoint; status = response.status; code = Option.bind (parsed response.body) (text "error") })

let authorize discovery client ~redirect =
  let registered =
    match client with
    | Configured { id; secret } -> Lwt.return_ok { id; secret }
    | Registered ->
        Option.fold
          ~none:(Lwt.return_error (`Oauth (No_client discovery.issuer)))
          ~some:(fun endpoint ->
            Lwt.map
              (Fun.flip Result.bind (fun (response : Http.response) ->
                   match (response.status, parsed response.body) with
                   | (200 | 201), Some json ->
                       Option.fold ~none:(Error (`Oauth (Malformed endpoint)))
                         ~some:(fun id -> Ok { id; secret = text "client_secret" json })
                         (text "client_id" json)
                   | (200 | 201), None -> Error (`Oauth (Malformed endpoint))
                   | _ -> Error (refusal endpoint response)))
              (Http.request
                 ~headers:[ "Content-Type: application/json"; "Accept: application/json" ]
                 ~body:
                   (Yojson.Safe.to_string
                      (`Assoc
                         ([
                            ("client_name", `String "TeaIDE");
                            ("redirect_uris", `List [ `String redirect ]);
                            ("grant_types", `List [ `String "authorization_code"; `String "refresh_token" ]);
                            ("response_types", `List [ `String "code" ]);
                            ("token_endpoint_auth_method", `String "none");
                          ]
                         @ Option.fold ~none:[] ~some:(fun scope -> [ ("scope", `String scope) ]) discovery.scope)))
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
        | '%' when i + 2 < n ->
            Option.fold
              ~none:(Buffer.add_char buffer '%'; go (i + 1))
              ~some:(fun code ->
                Buffer.add_char buffer (Char.chr code);
                go (i + 3))
              (int_of_string_opt ("0x" ^ String.sub text (i + 1) 2))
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
         match (response.status, parsed response.body) with
         | 200, Some json ->
             Option.fold ~none:(Error (`Oauth (Malformed endpoint)))
               ~some:(fun access ->
                 Ok
                   {
                     access;
                     refresh = Option.fold ~none:kept ~some:Option.some (text "refresh_token" json);
                     expires =
                       Option.map
                         (fun seconds -> Unix.gettimeofday () +. Float.of_int seconds)
                         (match Yojson.Safe.Util.member "expires_in" json with
                         | `Int seconds -> Some seconds
                         | `String seconds -> int_of_string_opt seconds
                         | _ -> None);
                     registration;
                     endpoint;
                     resource;
                   })
               (text "access_token" json)
         | 200, None -> Error (`Oauth (Malformed endpoint))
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
  let optional key value = Option.fold ~none:[] ~some:(fun value -> [ (key, value) ]) value in
  `Assoc
    ([
       ("access_token", `String grant.access);
       ("token_endpoint", `String grant.endpoint);
       ("resource", `String grant.resource);
       ("client_id", `String grant.registration.id);
     ]
    @ optional "refresh_token" (Option.map (fun token -> `String token) grant.refresh)
    @ optional "client_secret" (Option.map (fun secret -> `String secret) grant.registration.secret)
    @ optional "expires_at" (Option.map (fun at -> `Float at) grant.expires))

let grant_of_json json =
  match (text "access_token" json, text "token_endpoint" json, text "resource" json, text "client_id" json) with
  | Some access, Some endpoint, Some resource, Some id ->
      Some
        {
          access;
          refresh = text "refresh_token" json;
          expires =
            (match Yojson.Safe.Util.member "expires_at" json with
            | `Float at -> Some at
            | `Int at -> Some (Float.of_int at)
            | _ -> None);
          registration = { id; secret = text "client_secret" json };
          endpoint;
          resource;
        }
  | _ -> None

let json_of_discovery (discovery : discovery) =
  `Assoc
    [
      ("resource", `String discovery.resource);
      ("issuer", `String discovery.issuer);
      ("authorization_endpoint", `String discovery.authorization);
      ("token_endpoint", `String discovery.token);
      ("registration_endpoint", Option.fold ~none:`Null ~some:(fun url -> `String url) discovery.registration);
      ("scope", Option.fold ~none:`Null ~some:(fun scope -> `String scope) discovery.scope);
    ]
