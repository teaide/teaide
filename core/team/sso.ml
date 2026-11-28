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

let read ~folder =
  match Yojson.Safe.from_file (Filename.concat folder "sso.json") with
  | exception Sys_error _ -> Ok None
  | exception Yojson.Json_error report -> Error (`Sso (Unreadable_config report))
  | `Assoc fields -> (
      let text name = match List.assoc_opt name fields with Some (`String value) when String.trim value <> "" -> Some (String.trim value) | _ -> None in
      let roles =
        match List.assoc_opt "roles" fields with
        | Some (`Assoc pairs) ->
            List.fold_left
              (fun found (group, value) ->
                Result.bind found (fun found ->
                    match value with
                    | `String role -> Result.map (fun role -> found @ [ (group, role) ]) (Result.map_error (fun (`Role (Role.Unknown role)) -> "not a role: " ^ role) (Role.of_string role))
                    | _ -> Error ("not a role for " ^ group)))
              (Ok []) pairs
        | Some _ | None -> Error "no roles"
      in
      match (text "issuer", text "client_id", roles) with
      | Some issuer, Some client_id, Ok roles -> Ok (Some { issuer; client_id; groups_claim = Option.value ~default:"groups" (text "groups_claim"); roles })
      | _, _, Error report -> Error (`Sso (Unreadable_config report))
      | None, _, _ -> Error (`Sso (Unreadable_config "no issuer"))
      | _, None, _ -> Error (`Sso (Unreadable_config "no client_id")))
  | _ -> Error (`Sso (Unreadable_config "not an object"))

let role config groups =
  List.fold_left
    (fun best group ->
      Option.fold ~none:best
        ~some:(fun role -> Option.fold ~none:(Some role) ~some:(fun known -> Some (if Role.rank role > Role.rank known then role else known)) best)
        (List.assoc_opt group config.roles))
    None groups

let verify config ~secret ~nonce ~now token =
  let unpadded text = Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text |> Result.to_option in
  let open Result.Syntax in
  let json text = match Yojson.Safe.from_string text with json -> Ok json | exception Yojson.Json_error _ -> Error (`Sso Malformed_token) in
  match String.split_on_char '.' token with
  | [ header; payload; signature ] ->
      let* header_json = json (Option.value ~default:"" (unpadded header)) in
      let* () =
        match header_json with
        | `Assoc fields -> ( match List.assoc_opt "alg" fields with Some (`String "HS256") -> Ok () | Some (`String alg) -> Error (`Sso (Wrong_algorithm alg)) | _ -> Error (`Sso (Wrong_algorithm "")))
        | _ -> Error (`Sso Malformed_token)
      in
      let expected = Digestif.SHA256.(to_raw_string (hmac_string ~key:secret (header ^ "." ^ payload))) in
      let* () = match unpadded signature with Some given when Eqaf.equal given expected -> Ok () | Some _ | None -> Error (`Sso Bad_signature) in
      let* claims = json (Option.value ~default:"" (unpadded payload)) in
      let fields = match claims with `Assoc fields -> fields | _ -> [] in
      let text name = match List.assoc_opt name fields with Some (`String value) -> value | _ -> "" in
      let* () = if text "iss" = config.issuer then Ok () else Error (`Sso (Wrong_issuer (text "iss"))) in
      let* () =
        match List.assoc_opt "aud" fields with
        | Some (`String audience) when audience = config.client_id -> Ok ()
        | Some (`List audiences) when List.mem (`String config.client_id) audiences -> Ok ()
        | Some _ | None -> Error (`Sso Wrong_audience)
      in
      let* () =
        match List.assoc_opt "exp" fields with
        | Some (`Int exp) when float_of_int exp > now -> Ok ()
        | Some (`Float exp) when exp > now -> Ok ()
        | Some _ | None -> Error (`Sso Expired)
      in
      let* () = if Eqaf.equal (text "nonce") nonce && nonce <> "" then Ok () else Error (`Sso Wrong_nonce) in
      let* () = match List.assoc_opt "email_verified" fields with Some (`Bool false) | Some (`String "false") -> Error (`Sso Unverified_email) | Some _ | None -> Ok () in
      Ok
        {
          subject = text "sub";
          email = text "email";
          name = (match text "name" with "" -> text "email" | name -> name);
          groups = (match List.assoc_opt config.groups_claim fields with Some (`List groups) -> List.filter_map (function `String group -> Some group | _ -> None) groups | _ -> []);
        }
  | _ -> Error (`Sso Malformed_token)

type pending = { nonce : string; verifier : string; redirect : string; until : float }
type t = { pending : (string, pending) Hashtbl.t; endpoints : (string, string * string) Hashtbl.t }

let create () = { pending = Hashtbl.create 4; endpoints = Hashtbl.create 1 }

let discovered t config =
  match Hashtbl.find_opt t.endpoints config.issuer with
  | Some found -> Lwt.return_ok found
  | None ->
      Lwt.map
        (function
          | Ok ({ status = 200; body; _ } : Integration.Http.response) -> (
              match Yojson.Safe.from_string body with
              | `Assoc fields -> (
                  match (List.assoc_opt "authorization_endpoint" fields, List.assoc_opt "token_endpoint" fields) with
                  | Some (`String authorize), Some (`String token) ->
                      Hashtbl.replace t.endpoints config.issuer (authorize, token);
                      Ok (authorize, token)
                  | _ -> Error (`Sso (Undiscovered "no endpoints")))
              | _ -> Error (`Sso (Undiscovered "not an object"))
              | exception Yojson.Json_error report -> Error (`Sso (Undiscovered report)))
          | Ok { status; _ } -> Error (`Sso (Undiscovered (Printf.sprintf "status %d" status)))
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
              | Ok ({ status = 200; body; _ } : Integration.Http.response) -> (
                  match Yojson.Safe.from_string body with
                  | `Assoc fields -> (
                      match List.assoc_opt "id_token" fields with
                      | Some (`String id_token) -> verify config ~secret ~nonce:pending.nonce ~now id_token
                      | _ -> Error (`Sso (Exchange_failed "no id_token")))
                  | _ -> Error (`Sso (Exchange_failed "not an object"))
                  | exception Yojson.Json_error report -> Error (`Sso (Exchange_failed report)))
              | Ok { status; body; _ } -> Error (`Sso (Exchange_failed (Printf.sprintf "status %d: %s" status (if String.length body > 200 then String.sub body 0 200 else body))))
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
