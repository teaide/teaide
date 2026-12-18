open Jsonkit.Primitives
open Lwt.Syntax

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
type apple_name = { firstName : string; lastName : string } [@@deriving to_json]
type apple_user = { name : apple_name } [@@deriving to_json]

(** What a test expects the core to end up with. *)
type outcome =
  | Signed_as of { name : string; via : Cloud_wire.Via.t }
  | Refused_with of Cloud_wire.Problem.t
  | Ended_failed  (** The provider's answer came back and was refused; the core hears it failed. *)
  | Still_waiting  (** A forged answer is turned away and the sign-in keeps waiting for the real one. *)

let () =
  let port_of socket = match Unix.getsockname socket with Unix.ADDR_INET (_, port) -> port | Unix.ADDR_UNIX _ -> 0 in
  let free () =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
    let port = port_of socket in
    Unix.close socket;
    port
  in
  let cloud_port = free () and fake_port = free () in
  let fake = Printf.sprintf "http://127.0.0.1:%d" fake_port and base = Printf.sprintf "http://127.0.0.1:%d" cloud_port in
  let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-sign-in-%d" (Unix.getpid ())) in
  Sys.mkdir scratch 0o700;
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
  let client name = Printf.sprintf {|{"client_id": "%s-id", "client_secret": "%s-secret", "authorize_url": "%s/%s/authorize", "token_url": "%s/%s/token"|} name name fake name fake name in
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
             Printf.sprintf {|  "sso": [{"domain": "acme.test", "issuer": "%s/acme", "client_id": "acme-id", "client_secret": "acme-secret"}]|} fake;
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
      | _ -> String.equal (field "client_secret") (provider ^ "-secret")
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
            let claims ~iss ~sub ?name ?tid ?oid email =
              (id_claims_to_json { iss; sub; aud = found.client; exp = now + 600; iat = now; nonce = Option.value ~default:"" found.nonce; email; name; tid; oid } :> Yojson.Safe.t)
            in
            let signed = Openid.Jwt.hs256 ~secret:(provider ^ "-secret") in
            match provider with
            | "github" -> json (tokens_to_json { access_token = "github-token"; id_token = None })
            | "google" -> json (tokens_to_json { access_token = "x"; id_token = Some (signed (claims ~iss:(fake ^ "/google") ~sub:"g-118" ~name:"Gina Google" "gina@gmail.test")) })
            | "microsoft" ->
                json
                  (tokens_to_json
                     {
                       access_token = "x";
                       id_token = Some (signed (claims ~iss:(fake ^ "/tenant-7/v2.0") ~sub:"pairwise" ~tid:"tenant-7" ~oid:"object-9" ~name:"Mika Microsoft" "mika@outlook.test"));
                     })
            | "apple" ->
                json
                  (tokens_to_json
                     { access_token = "x"; id_token = Some (Openid.Jwt.es256 provider_key ~kid:"apple" (claims ~iss:(fake ^ "/apple") ~sub:"001234.apple" "relay@privaterelay.test")) })
            | _ -> json (tokens_to_json { access_token = "x"; id_token = Some (signed (claims ~iss:(fake ^ "/acme") ~sub:"acme-77" ~name:"Ada Acme" "ada@acme.test")) })))
  in
  let fake_routes =
    Dream.router
      [
        Dream.get "/:provider/authorize" authorize;
        Dream.post "/:provider/token" token;
        Dream.get "/github/user" (fun request ->
            match Dream.header request "Authorization" with
            | Some "Bearer github-token" -> json (github_user_to_json { id = 4242; login = "octo"; name = "Octo Cat" })
            | _ -> Dream.json ~status:`Unauthorized "{}");
        Dream.get "/acme/.well-known/openid-configuration" (fun _ ->
            json (discovery_to_json { issuer = fake ^ "/acme"; authorization_endpoint = fake ^ "/acme/authorize"; token_endpoint = fake ^ "/acme/token" }));
      ]
  in
  let store = Result.get_ok (Cloud_server.Store.open_ (Filename.concat scratch "cloud.sqlite")) in
  let stop, stopping = Lwt.wait () in
  let browsed = Lwt_mvar.create_empty () in
  let failures = ref [] in
  let expect what holds = match holds with true -> () | false -> failures := what :: !failures in
  let fetched request =
    Lwt.map (function Ok (response : Openid.Fetch.response) -> response | Error (`Fetch report) -> { status = 0; headers = []; body = report }) (Openid.Fetch.fetch request)
  in
  let contains needle haystack = Option.is_some (Re.exec_opt (Re.compile (Re.str needle)) haystack) in
  let grant_of body =
    let field name = Option.map (fun group -> Re.Group.get group 1) (Re.exec_opt (Re.compile (Re.seq [ Re.str ("\"" ^ name ^ "\":\""); Re.group (Re.rep1 (Re.compl [ Re.char '"' ])) ])) body) in
    (Option.value ~default:"" (field "code"), Option.value ~default:"" (field "state"))
  in
  let run (label, way, browser, wanted) =
    let device = Option.get (Cloud_wire.Name.of_string label) in
    let folder = Filename.concat scratch label in
    Sys.mkdir folder 0o700;
    let account =
      Cloud.Account.create ~config:folder ~server:(Cloud_wire.Origin.of_string base) ~device ~browse:(fun url -> Lwt_mvar.put browsed url) ~every:0.1 ~changed:ignore
    in
    let* begun = Cloud.Account.begin_ account way in
    match (begun, wanted) with
    | Error (`Client (Cloud.Client.Refused problem)), Refused_with expected -> Lwt.return (expect (label ^ ": refused as expected") (problem = expected))
    | Error _, _ -> Lwt.return (expect (label ^ ": begins") false)
    | Ok _, Refused_with _ -> Lwt.return (expect (label ^ ": is refused") false)
    | Ok started, (Signed_as _ | Ended_failed | Still_waiting) ->
        let* page = Lwt_mvar.take browsed in
        expect (label ^ ": the browser opens the page the server named") (String.equal page started.page);
        let* shown = fetched (Get { url = page; headers = [] }) in
        expect (label ^ ": the page shows the same code") (shown.status = 200 && contains (Cloud_wire.User_code.to_string started.code) shown.body);
        let* sent = fetched (Get { url = page ^ "/continue"; headers = [] }) in
        let location = Option.value ~default:"" (List.assoc_opt "location" sent.headers) in
        expect (label ^ ": continuing sends the browser to the provider") (sent.status = 303 && String.starts_with ~prefix:fake location);
        expect (label ^ ": with PKCE") (contains "code_challenge_method=S256" location);
        let* granted = fetched (Get { url = location; headers = [] }) in
        let code, state = grant_of granted.body in
        let* (back : Openid.Fetch.response) = browser ~code ~state in
        let rec settled tries =
          match (Cloud.Account.standing account, Cloud.Account.attempt account) with
          | Signed_in credentials, Idle -> Lwt.return (`Signed credentials)
          | _, Ended ended -> Lwt.return (`Ended ended)
          | _ when tries = 0 -> Lwt.return `Timed_out
          | _ -> Lwt.bind (Lwt_unix.sleep 0.1) (fun () -> settled (tries - 1))
        in
        let+ ended = match wanted with Still_waiting -> Lwt.map (fun () -> `Waiting) (Lwt_unix.sleep 0.5) | _ -> settled 100 in
        match (ended, wanted) with
        | `Signed (credentials : Cloud.Credentials.t), Signed_as { name; via } ->
            expect (label ^ ": the page says signed in") (back.status = 200 && contains "signed in" back.body);
            expect (label ^ ": signed in as " ^ name) (String.equal (Cloud_wire.Name.to_string credentials.account.name) name);
            expect (label ^ ": with " ^ Cloud_wire.Via.to_string via) (credentials.via = via)
        | `Ended (Cloud.Account.Failed _), Ended_failed -> expect (label ^ ": the page says it failed") (back.status = 401)
        | `Waiting, Still_waiting ->
            expect (label ^ ": a forged state is unknown") (back.status = 404);
            expect (label ^ ": the sign-in still waits") (match Cloud.Account.attempt account with Pending _ -> true | Idle | Ended _ -> false);
            expect (label ^ ": and stops when asked") (Result.is_ok (Cloud.Account.stop account))
        | _ -> expect (label ^ ": ends as expected") false
  in
  let callback provider ~code ~state = fetched (Get { url = Printf.sprintf "%s/sign-in/callback/%s?%s" base provider (Openid.Fetch.form [ ("code", code); ("state", state) ]); headers = [] }) in
  let cases =
    [
      ("github-mac", Cloud_wire.Pending.With Github, callback "github", Signed_as { name = "Octo Cat"; via = With Github });
      ("google-mac", With Google, callback "google", Signed_as { name = "Gina Google"; via = With Google });
      ("microsoft-mac", With Microsoft, callback "microsoft", Signed_as { name = "Mika Microsoft"; via = With Microsoft });
      ( "apple-mac",
        With Apple,
        (fun ~code ~state ->
          fetched
            (Post
               {
                 url = base ^ "/sign-in/callback/apple";
                 headers = [];
                 form = [ ("code", code); ("state", state); ("user", Yojson.Safe.to_string (apple_user_to_json { name = { firstName = "Ana"; lastName = "Apple" } } :> Yojson.Safe.t)) ];
               })),
        Signed_as { name = "Ana Apple"; via = With Apple } );
      ("sso-mac", At_work (Option.get (Cloud_wire.Email.of_string "ada@acme.test")), callback "sso", Signed_as { name = "Ada Acme"; via = At_work });
      ("forged-mac", With Github, (fun ~code ~state:_ -> callback "github" ~code ~state:"forged"), Still_waiting);
      ("crossed-mac", With Google, callback "github", Ended_failed);
      ("unknown-domain", At_work (Option.get (Cloud_wire.Email.of_string "bob@nowhere.test")), callback "sso", Refused_with (No_sso "nowhere.test"));
    ]
  in
  let origin = Option.get (Cloud_wire.Origin.of_string base) in
  let checks () =
    let* offer = Cloud.Client.offer origin in
    expect "the server offers the four providers and SSO, and no local sign-in"
      (match offer with Ok offer -> List.length offer.providers = 4 && offer.at_work = Sso_offered && offer.local = No_local | Error _ -> false);
    let* () = Lwt_list.iter_s run cases in
    let* () = run ("github-ipad", With Github, callback "github", Signed_as { name = "Octo Cat"; via = With Github }) in
    let account label = match Cloud.Credentials.read ~config:(Filename.concat scratch label) with Ok (Signed_in credentials) -> Some credentials.account.id | Ok Signed_out | Error _ -> None in
    expect "the same GitHub user gets the same account on a second device" (Option.equal Cloud_wire.Account.Id.equal (account "github-mac") (account "github-ipad"));
    expect "another provider's person gets another account"
      (Option.fold ~none:false ~some:(fun google -> not (Option.equal Cloud_wire.Account.Id.equal (Some google) (account "github-mac"))) (account "google-mac"));
    let name = Option.get (Cloud_wire.Name.of_string "Mac") in
    let+ local = Cloud.Client.login ~config:(Filename.concat scratch "local") ~server:origin ~name ~device:name in
    expect "the local sign-in is off" (match local with Error (`Client (Cloud.Client.Refused Local_off)) -> true | _ -> false)
  in
  let server = Dream.serve ~interface:"127.0.0.1" ~port:cloud_port ~stop (Cloud_server.Service.handler store config { rate = 1048576.; burst = 1048576. } ~idle:60.) in
  let provider = Dream.serve ~interface:"127.0.0.1" ~port:fake_port ~stop fake_routes in
  Lwt_main.run
    (Lwt.pick
       [
         Lwt.join [ server; provider ];
         (let* () = Lwt_unix.sleep 0.3 in
          let* () = checks () in
          Lwt.wakeup_later stopping ();
          Lwt.return_unit);
         Lwt.map (fun () -> expect "the run finishes within a minute" false) (Lwt_unix.sleep 60.);
       ]);
  Cloud_server.Store.close store;
  ignore (Sys.command ("rm -rf " ^ Filename.quote scratch));
  match !failures with
  | [] -> print_endline "signed in offline with GitHub, Google, Microsoft, Apple and a company's SSO through fake providers"
  | failures ->
      List.iter prerr_endline (List.rev failures);
      exit 1
