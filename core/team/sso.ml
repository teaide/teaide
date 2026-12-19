type config = { issuer : string; client_id : string; groups_claim : string; roles : (string * Role.t) list }
type claims = { subject : string; email : string; name : string; groups : string list }

type error =
  | Unreadable_config of string
  | Undiscovered of string
  | Unknown_state
  | Exchange_failed of string
  | Malformed_token
  | Wrong_algorithm of string
  | Bad_signature
  | Wrong_issuer of string
  | Wrong_audience
  | Expired
  | Wrong_nonce
  | Unverified_email
  | No_role of string list

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type config = {
    issuer : string option; [@option]
    client_id : string option; [@option]
    groups_claim : string option; [@option]
    roles : Derived.Foreign.t Derived.Keyed.t option; [@option]
  }
  [@@deriving of_json]

  type discovery = {
    authorization_endpoint : string option; [@option]
    token_endpoint : string option; [@option]
  }
  [@@deriving of_json]

  type exchange = { id_token : string option [@option] } [@@deriving of_json]

  let first_fields decode json =
    let Derived.Keyed.Keyed fields = Derived.Keyed.of_json Derived.Foreign.of_json json in
    let seen = Hashtbl.create (List.length fields) in
    let fields =
      List.filter_map
        (fun ((name, _) as field) ->
          match Hashtbl.find_opt seen name with
          | Some () -> None
          | None ->
              Hashtbl.add seen name ();
              Some field)
        fields
    in
    (decode (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed fields)), fields)
end

let read ~folder =
  match Yojson.Safe.from_file (Filename.concat folder "sso.json") with
  | exception Sys_error _ -> Ok None
  | exception Yojson.Json_error report -> Error (`Sso (Unreadable_config report))
  | json -> (
      match Derived.read (Wire.first_fields Wire.config_of_json) json with
      | Error _ -> Error (`Sso (Unreadable_config "not an object"))
      | Ok ((given : Wire.config), _) -> (
          let text value = Derived.Words.spoken value in
          let roles =
            match given.roles with
            | Some (Derived.Keyed.Keyed pairs) ->
                List.fold_left
                  (fun found (group, value) ->
                    Result.bind found (fun found ->
                        match Derived.Foreign.given value with
                        | `String role ->
                            Result.map (fun role -> found @ [ (group, role) ])
                              (Result.map_error (fun (`Role (Role.Unknown role)) -> "not a role: " ^ role) (Role.of_string role))
                        | _ -> Error ("not a role for " ^ group)))
                  (Ok []) pairs
            | None -> Error "no roles"
          in
          match (text given.issuer, text given.client_id, roles) with
          | Some issuer, Some client_id, Ok roles ->
              Ok (Some { issuer; client_id; groups_claim = Option.value ~default:"groups" (text given.groups_claim); roles })
          | _, _, Error report -> Error (`Sso (Unreadable_config report))
          | None, _, _ -> Error (`Sso (Unreadable_config "no issuer"))
          | _, None, _ -> Error (`Sso (Unreadable_config "no client_id"))))

let role config groups =
  List.fold_left
    (fun best group ->
      Option.fold ~none:best
        ~some:(fun role -> Option.fold ~none:(Some role) ~some:(fun known -> Some (if Role.rank role > Role.rank known then role else known)) best)
        (List.assoc_opt group config.roles))
    None groups

let verify config ~secret ~nonce ~now token =
  Result.bind
    (Result.map_error
       (fun (`Id_token (error : Openid.Id_token.error)) ->
         `Sso
           (match error with
           | Malformed | No_subject -> Malformed_token
           | Unsigned -> Wrong_algorithm "none"
           | Wrong_algorithm alg -> Wrong_algorithm alg
           | Bad_signature -> Bad_signature
           | Wrong_issuer issuer -> Wrong_issuer issuer
           | Wrong_audience -> Wrong_audience
           | Expired -> Expired
           | Wrong_nonce -> Wrong_nonce))
       (Openid.Id_token.verify { trust = Shared_secret secret; issuer = Exactly [ config.issuer ]; audience = config.client_id; nonce; now } token))
    (fun (claims : Openid.Id_token.claims) ->
      match claims.email_verified with
      | Unverified -> Error (`Sso Unverified_email)
      | Verified | Unsaid ->
          let email = Option.value ~default:"" claims.email in
          let groups =
            Option.fold ~none:[]
              ~some:(fun value ->
                match Derived.read (Derived.Sifted.of_json Jsonkit.Primitives.string_of_json) value with
                | Ok (Derived.Sifted.Sifted groups) -> groups
                | Error _ -> [])
              (List.assoc_opt config.groups_claim claims.others)
          in
          Ok { subject = claims.subject; email; name = (match Option.value ~default:"" claims.name with "" -> email | name -> name); groups })

type pending = { nonce : string; verifier : string; redirect : string; until : float }
type t = { pending : (string, pending) Hashtbl.t; endpoints : (string, string * string) Hashtbl.t }

let create () = { pending = Hashtbl.create 4; endpoints = Hashtbl.create 1 }

let discovered t config =
  match Hashtbl.find_opt t.endpoints config.issuer with
  | Some found -> Lwt.return_ok found
  | None ->
      Lwt.map
        (function
          | Ok ({ status = Named Success; body; _ } : Integration.Http.response) -> (
              match Yojson.Safe.from_string body with
              | json -> (
                  match Derived.read (Wire.first_fields Wire.discovery_of_json) json with
                  | Ok ({ authorization_endpoint = Some authorize; token_endpoint = Some token }, _) ->
                      Hashtbl.replace t.endpoints config.issuer (authorize, token);
                      Ok (authorize, token)
                  | Ok _ -> Error (`Sso (Undiscovered "no endpoints"))
                  | Error _ -> Error (`Sso (Undiscovered "not an object")))
              | exception Yojson.Json_error report -> Error (`Sso (Undiscovered report)))
          | Ok { status; _ } -> Error (`Sso (Undiscovered (Printf.sprintf "status %d" (Status.code status))))
          | Error (`Http (Integration.Http.Unreachable report)) -> Error (`Sso (Undiscovered report)))
        (Integration.Http.request ~headers:[ "Accept: application/json" ] Api.Get (config.issuer ^ "/.well-known/openid-configuration"))

let start t config ~redirect ~now ~entropy =
  let encoded bytes = Base64.encode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet bytes in
  Lwt_result.map
    (fun (authorize, _) ->
      let hex text = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq text))) in
      let state = hex (String.sub entropy 0 16) and nonce = hex (String.sub entropy 16 16) and verifier = encoded (String.sub entropy 32 32) in
      Hashtbl.filter_map_inplace (fun _ pending -> if pending.until > now then Some pending else None) t.pending;
      Hashtbl.replace t.pending state { nonce; verifier; redirect; until = now +. 600. };
      authorize ^ (if String.contains authorize '?' then "&" else "?")
      ^ Integration.Http.form
          [
            ("response_type", "code");
            ("client_id", config.client_id);
            ("redirect_uri", redirect);
            ("scope", "openid email profile groups");
            ("state", state);
            ("nonce", nonce);
            ("code_challenge", encoded Digestif.SHA256.(to_raw_string (digest_string verifier)));
            ("code_challenge_method", "S256");
          ])
    (discovered t config)

let finish t config ~secret ~state ~code ~now =
  match Hashtbl.find_opt t.pending state with
  | Some pending when pending.until > now ->
      Hashtbl.remove t.pending state;
      Lwt_result.bind (discovered t config) (fun (_, token) ->
          Lwt.map
            (function
              | Ok ({ status = Named Success; body; _ } : Integration.Http.response) -> (
                  match Yojson.Safe.from_string body with
                  | json -> (
                      match Derived.read (Wire.first_fields Wire.exchange_of_json) json with
                      | Ok ({ id_token = Some id_token }, _) -> verify config ~secret ~nonce:pending.nonce ~now id_token
                      | Ok _ -> Error (`Sso (Exchange_failed "no id_token"))
                      | Error _ -> Error (`Sso (Exchange_failed "not an object")))
                  | exception Yojson.Json_error report -> Error (`Sso (Exchange_failed report)))
              | Ok { status; body; _ } -> Error (`Sso (Exchange_failed (Printf.sprintf "status %d: %s" (Status.code status) (if String.length body > 200 then String.sub body 0 200 else body))))
              | Error (`Http (Integration.Http.Unreachable report)) -> Error (`Sso (Exchange_failed report)))
            (Integration.Http.request
               ~headers:[ "Content-Type: application/x-www-form-urlencoded"; "Accept: application/json" ]
               ~body:
                 (Integration.Http.form
                    [
                      ("grant_type", "authorization_code");
                      ("code", code);
                      ("redirect_uri", pending.redirect);
                      ("client_id", config.client_id);
                      ("client_secret", secret);
                      ("code_verifier", pending.verifier);
                    ])
               Api.Post token))
  | Some _ | None -> Lwt.return_error (`Sso Unknown_state)
