open Jsonkit.Primitives
open Lwt.Syntax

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
  let blank = { Fake_idp.user = 0; login = ""; name = ""; subject = ""; email = ""; tenant = ""; object_id = ""; access = "x" } in
  let person = function
    | "github" -> { blank with user = 4242; login = "octo"; name = "Octo Cat"; access = "github-token" }
    | "google" -> { blank with subject = "g-118"; name = "Gina Google"; email = "gina@gmail.test" }
    | "microsoft" -> { blank with subject = "pairwise"; tenant = "tenant-7"; object_id = "object-9"; name = "Mika Microsoft"; email = "mika@outlook.test" }
    | "apple" -> { blank with subject = "001234.apple"; email = "relay@privaterelay.test" }
    | _ -> { blank with subject = "acme-77"; name = "Ada Acme"; email = "ada@acme.test" }
  in
  let { Fake_idp.config; routes = fake_routes; _ } = Fake_idp.make ~scratch ~base ~fake ~secret:(fun provider -> provider ^ "-secret") ~person in
  let store = Result.get_ok (Cloud_server.Store.open_ (Filename.concat scratch "cloud.sqlite")) in
  let stop, stopping = Lwt.wait () in
  let browsed = Lwt_mvar.create_empty () in
  let failures = ref [] in
  let expect what holds = match holds with true -> () | false -> failures := what :: !failures in
  let fetched request =
    Lwt.map (function Ok (response : Openid.Fetch.response) -> response | Error (`Fetch report) -> { status = Status.of_code 0; headers = []; body = report }) (Openid.Fetch.fetch request)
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
        expect (label ^ ": the page shows the same code") (Status.code shown.status = 200 && contains (Cloud_wire.User_code.to_string started.code) shown.body);
        let* sent = fetched (Get { url = page ^ "/continue"; headers = [] }) in
        let location = Option.value ~default:"" (List.assoc_opt "location" sent.headers) in
        expect (label ^ ": continuing sends the browser to the provider") (Status.code sent.status = 303 && String.starts_with ~prefix:fake location);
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
            expect (label ^ ": the page says signed in") (Status.code back.status = 200 && contains "signed in" back.body);
            expect (label ^ ": signed in as " ^ name) (String.equal (Cloud_wire.Name.to_string credentials.account.name) name);
            expect (label ^ ": with " ^ Cloud_wire.Via.to_string via) (credentials.via = via)
        | `Ended (Cloud.Account.Failed _), Ended_failed -> expect (label ^ ": the page says it failed") (Status.code back.status = 401)
        | `Waiting, Still_waiting ->
            expect (label ^ ": a forged state is unknown") (Status.code back.status = 404);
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
  let server = Dream.serve ~interface:"127.0.0.1" ~port:cloud_port ~stop (Cloud_server.Service.handler store config { Cloud_server.Service.launch with relay = { rate = 1048576.; burst = 1048576. } } ~idle:60.) in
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
