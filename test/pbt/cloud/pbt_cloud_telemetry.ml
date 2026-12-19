open QCheck2
open Jsonkit.Primitives

type apple_name = { firstName : string; lastName : string } [@@deriving to_json]
type apple_user = { name : apple_name } [@@deriving to_json]

(** One generated run: who signs in where, under which client secret, from which devices, with what stream data. *)
type case = {
  provider : string;  (** [github], [google], [microsoft], [apple] or [sso]. *)
  person : Fake_idp.person;
  given : string * string;  (** The first and last name Apple's form post carries. *)
  local : string;  (** The local part of the work email typed for SSO. *)
  client : string;
  devices : string * string;
  frames : string list;
  trace : string;  (** 32 hex digits: the trace id a caller sends in [traceparent]. *)
}

let () =
  let port_of socket = match Unix.getsockname socket with Unix.ADDR_INET (_, port) -> port | Unix.ADDR_UNIX _ -> 0 in
  let free () =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
    let port = port_of socket in
    Unix.close socket;
    port
  in
  let received = ref [] and guard = Mutex.create () in
  let bodies () = Mutex.protect guard (fun () -> !received) in
  let receiver = Unix.socket PF_INET SOCK_STREAM 0 in
  Unix.setsockopt receiver SO_REUSEADDR true;
  Unix.bind receiver (ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen receiver 16;
  let rec accepting () =
    (match Unix.accept receiver with
    | exception Unix.Unix_error (EINTR, _, _) -> ()
    | client, _ ->
        ignore
          (Thread.create
             (fun client ->
               let input = Unix.in_channel_of_descr client and output = Unix.out_channel_of_descr client in
               let rec requests () =
                 let first = input_line input in
                 let path = match String.split_on_char ' ' first with _ :: path :: _ -> path | _ -> "" in
                 let rec headers (length, continue) =
                   match String.trim (input_line input) with
                   | "" -> (length, continue)
                   | line -> (
                       match String.index_opt line ':' with
                       | None -> headers (length, continue)
                       | Some at -> (
                           let value = String.trim (String.sub line (at + 1) (String.length line - at - 1)) in
                           match String.lowercase_ascii (String.sub line 0 at) with
                           | "content-length" -> headers (int_of_string value, continue)
                           | "expect" -> headers (length, `Continue)
                           | _ -> headers (length, continue)))
                 in
                 let length, continue = headers (0, `Straight) in
                 (match continue with
                 | `Continue ->
                     output_string output "HTTP/1.1 100 Continue\r\n\r\n";
                     flush output
                 | `Straight -> ());
                 let body = really_input_string input length in
                 Mutex.protect guard (fun () -> received := (path, body) :: !received);
                 output_string output "HTTP/1.1 200 OK\r\nContent-Type: application/x-protobuf\r\nContent-Length: 0\r\n\r\n";
                 flush output;
                 requests ()
               in
               (try requests () with End_of_file | Sys_error _ | Failure _ -> ());
               try Unix.close client with Unix.Unix_error _ -> ())
             client));
    accepting ()
  in
  ignore (Thread.create accepting ());
  let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-cloud-telemetry-%d" (Unix.getpid ())) in
  Sys.mkdir scratch 0o700;
  let settings_file = Filename.concat scratch "telemetry.env" in
  Out_channel.with_open_bin settings_file (fun channel ->
      Printf.fprintf channel "# the test's own OTLP receiver\n\nOTEL_EXPORTER_OTLP_ENDPOINT=\"http://127.0.0.1:%d\"\nOTEL_RESOURCE_ATTRIBUTES=deployment.environment=pbt-telemetry\n"
        (port_of receiver));
  List.iter (fun name -> Unix.putenv name "") [ "OTEL_EXPORTER_OTLP_ENDPOINT"; "OTEL_RESOURCE_ATTRIBUTES" ];
  (match Result.bind (Telemetry.Server.Settings.read settings_file) (fun settings -> Telemetry.Server.start ~name:"teaide-cloud" ~settings ()) with
  | Ok Otlp -> ()
  | Ok Off | Error _ ->
      prerr_endline "the server's telemetry did not start from the settings file";
      exit 1);
  let secrets = ref [] in
  let contains needle haystack = Option.is_some (Re.exec_opt (Re.compile (Re.str needle)) haystack) in
  let leaks kept = List.find_map (fun (path, body) -> List.find_map (fun (kind, value) -> if contains value body then Some (kind, path) else None) kept) (bodies ()) in
  let octets text = String.init (String.length text / 2) (fun at -> Char.chr (int_of_string ("0x" ^ String.sub text (2 * at) 2))) in
  let named text = Option.get (Cloud_wire.Name.of_string text) in
  let flow index case =
    let open Lwt.Syntax in
    let kept = ref [] in
    let keep kind value = if String.length value >= 6 then kept := (kind, value) :: !kept in
    let cloud_port = free () and fake_port = free () in
    let base = Printf.sprintf "http://127.0.0.1:%d" cloud_port and fake = Printf.sprintf "http://127.0.0.1:%d" fake_port in
    let folder = Filename.concat scratch (string_of_int index) in
    Sys.mkdir folder 0o700;
    let idp = Fake_idp.make ~scratch:folder ~base ~fake ~secret:(fun provider -> provider ^ "-" ^ case.client) ~person:(fun _ -> case.person) in
    keep "client secret" case.client;
    List.iter
      (fun line -> if String.length line >= 20 && not (String.starts_with ~prefix:"-----" line) then keep "Apple's private key" line)
      (String.split_on_char '\n' (In_channel.with_open_bin idp.key_file In_channel.input_all));
    keep "provider user id" (string_of_int case.person.user);
    List.iter (keep "provider's account") [ case.person.login; case.person.subject; case.person.tenant; case.person.object_id ];
    List.iter (keep "person's name") [ case.person.name; fst case.given; snd case.given ];
    keep "email" case.person.email;
    keep "typed email" (case.local ^ "@acme.test");
    keep "access token" case.person.access;
    List.iter (keep "device name") [ fst case.devices; snd case.devices ];
    List.iter (keep "frame data") case.frames;
    let store = Result.get_ok (Cloud_server.Store.open_ (Filename.concat folder "cloud.sqlite")) in
    let stop, stopping = Lwt.wait () in
    let server = Dream.serve ~interface:"127.0.0.1" ~port:cloud_port ~stop (Cloud_server.Service.handler store idp.config { Cloud_server.Service.launch with relay = { rate = 1048576.; burst = 1048576. } } ~idle:60.) in
    let provider = Dream.serve ~interface:"127.0.0.1" ~port:fake_port ~stop idp.routes in
    let origin = Option.get (Cloud_wire.Origin.of_string base) in
    let fetched request =
      Lwt.map (function Ok (response : Openid.Fetch.response) -> response | Error (`Fetch report) -> { status = Status.of_code 0; headers = []; body = report }) (Openid.Fetch.fetch request)
    in
    let found name text =
      Option.map (fun group -> Re.Group.get group 1) (Re.exec_opt (Re.compile (Re.seq [ Re.str name; Re.group (Re.rep1 (Re.compl [ Re.set "&\"" ])) ])) text)
    in
    let way provider =
      match Cloud_wire.Provider.of_string provider with
      | Some provider -> Cloud_wire.Pending.With provider
      | None -> At_work (Option.get (Cloud_wire.Email.of_string (case.local ^ "@acme.test")))
    in
    let browsed provider ~answered =
      let* started = Cloud.Client.start origin (way provider) in
      match started with
      | Error _ -> Lwt.return_none
      | Ok started ->
          keep "poll secret" (Cloud_wire.Pending.Poll.to_string started.poll);
          keep "poll secret's octets" (Cloud_wire.Pending.Poll.secret started.poll);
          keep "user code" (Cloud_wire.User_code.to_string started.code);
          keep "sign-in page" (Filename.basename started.page);
          let* _ = fetched (Get { url = started.page; headers = [] }) in
          let* sent = fetched (Get { url = started.page ^ "/continue"; headers = [] }) in
          let location = Option.value ~default:"" (List.assoc_opt "location" sent.headers) in
          List.iter (fun name -> Option.iter (keep ("OAuth " ^ name)) (found (name ^ "=") location)) [ "state"; "nonce"; "code_challenge" ];
          let* granted = fetched (Get { url = location; headers = [] }) in
          let code = Option.value ~default:"" (found "\"code\":\"" granted.body) and state = Option.value ~default:"" (found "\"state\":\"" granted.body) in
          keep "OAuth code" code;
          let* _ =
            match answered with
            | "apple" ->
                fetched
                  (Post
                     {
                       url = base ^ "/sign-in/callback/apple";
                       headers = [];
                       form =
                         [
                           ("code", code);
                           ("state", state);
                           ("user", Yojson.Safe.to_string (apple_user_to_json { name = { firstName = fst case.given; lastName = snd case.given } } :> Yojson.Safe.t));
                         ];
                     })
            | answered -> fetched (Get { url = Printf.sprintf "%s/sign-in/callback/%s?%s" base answered (Openid.Fetch.form [ ("code", code); ("state", state) ]); headers = [] })
          in
          let rec polled tries =
            let* asked = Cloud.Client.poll origin started.poll in
            match asked with
            | Ok (Cloud_wire.Pending.Signed answer) -> Lwt.return_some answer
            | Ok Waiting when tries > 0 -> Lwt.bind (Lwt_unix.sleep 0.1) (fun () -> polled (tries - 1))
            | Ok Waiting | Error _ -> Lwt.return_none
          in
          polled 30
    in
    let crossed = match case.provider with "google" -> "github" | _ -> "google" in
    let linked (answer : Cloud_wire.Sign_in.answer) =
      keep "account session" (Cloud_wire.Session.to_string answer.session);
      keep "account session's octets" (Cloud_wire.Session.secret answer.session);
      keep "account name" (Cloud_wire.Name.to_string answer.account.name);
      let device label name =
        let* login = Cloud.Client.enrol ~config:(Filename.concat folder label) ~server:origin answer ~device:(named name) in
        let credentials = (Result.get_ok login).credentials in
        let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets in
        keep "device key" (encoded (Cloud_wire.Public_key.Sign.to_octets credentials.device.sign));
        keep "device key" (encoded (Cloud_wire.Public_key.Box.to_octets credentials.device.box));
        let* session = Cloud.Client.session credentials in
        let session = (Result.get_ok session).session in
        keep "device session" (Cloud_wire.Session.to_string session);
        keep "device session's octets" (Cloud_wire.Session.secret session);
        let+ socket = Cloud.Socket.connect origin ~path:"/link" ~authorization:(Cloud_wire.Session.authorization session) in
        (credentials, Result.get_ok socket)
      in
      let* serving, server_socket = device "one" (fst case.devices) in
      let* _, dialing_socket = device "two" (snd case.devices) in
      let sent socket messages = Cloud.Socket.send socket (Yojson.Safe.to_string (Cloud_wire.Link.Up.batch_to_json messages)) in
      let rec taken socket =
        let* heard = Cloud.Socket.receive socket in
        match Option.map (fun text -> Cloud_wire.Link.Down.of_json (Yojson.Safe.from_string text)) heard with
        | None -> Lwt.return_unit
        | Some (Ok Taken) -> Lwt.return_unit
        | Some _ -> taken socket
      in
      let rec carried frames =
        let* heard = Cloud.Socket.receive server_socket in
        match Option.map (fun text -> Cloud_wire.Link.Down.of_json (Yojson.Safe.from_string text)) heard with
        | None | Some (Ok (Closed _)) -> Lwt.return (List.rev frames)
        | Some (Ok (Frame { data; _ })) -> carried (data :: frames)
        | Some _ -> carried frames
      in
      let* () = sent server_socket [ Serve { origin = Option.get (Cloud_wire.Origin.of_string "http://127.0.0.1:9"); candidates = [] } ] in
      let* () = taken server_socket in
      let stream = Cloud_wire.Stream.Id.fresh Cloud_seal.Entropy.octets in
      let* frames, () =
        Lwt.both (carried [])
          (let* () = sent dialing_socket [ Open { stream; peer = serving.device.id } ] in
           let* () = taken dialing_socket in
           let* () = sent dialing_socket (List.map (fun data -> Cloud_wire.Link.Up.Frame { stream; data }) case.frames @ [ Close { stream } ]) in
           taken dialing_socket)
      in
      let* () = Cloud.Socket.close dialing_socket in
      let+ () = Cloud.Socket.close server_socket in
      frames
    in
    let rec listening port tries =
      let socket = Lwt_unix.socket PF_INET SOCK_STREAM 0 in
      let* reached =
        Lwt.catch
          (fun () -> Lwt.map Result.ok (Lwt_unix.connect socket (ADDR_INET (Unix.inet_addr_loopback, port))))
          (fun _ -> Lwt.return (Error (Printf.sprintf "nothing listened on port %d" port)))
      in
      let* () = Lwt_unix.close socket in
      match (reached, tries) with
      | Ok (), _ | Error _, 0 -> Lwt.return reached
      | Error _, _ ->
          let* () = Lwt_unix.sleep 0.01 in
          listening port (tries - 1)
    in
    let run () =
      let* cloud = listening cloud_port 500 and* provider = listening fake_port 500 in
      match Result.bind cloud (fun () -> provider) with
      | Error report -> Lwt.return (Error report)
      | Ok () -> (
          let* _ = fetched (Get { url = base ^ "/sign-in/providers"; headers = [ Printf.sprintf "traceparent: 00-%s-%s-01" case.trace "00f067aa0ba902b7" ] }) in
          let* signed = browsed case.provider ~answered:(match case.provider with "sso" -> "sso" | other -> other) in
          let* refused = browsed crossed ~answered:case.provider in
          match (signed, refused) with
          | None, _ -> Lwt.return (Error "the sign-in did not finish")
          | Some _, Some _ -> Lwt.return (Error "a sign-in answered at another provider's address went through")
          | Some answer, None ->
              let+ frames = linked answer in
              if frames = case.frames then Ok () else Error "the relay did not carry the frames")
    in
    let finished =
      Lwt_main.run
        (let* finished = Lwt.pick [ run (); Lwt.map (fun () -> Error "the flow took over a minute") (Lwt_unix.sleep 60.) ] in
         Lwt.wakeup_later stopping ();
         let+ () = Lwt.join [ server; provider ] in
         finished)
    in
    Cloud_server.Store.close store;
    secrets := !kept @ !secrets;
    let rec exported tries =
      match (List.exists (fun (_, body) -> contains (octets case.trace) body) (bodies ()), tries) with
      | true, _ | false, 0 -> ()
      | false, _ ->
          Thread.delay 0.1;
          exported (tries - 1)
    in
    exported 50;
    match (finished, leaks !kept) with
    | Error report, _ -> Test.fail_reportf "case %d: %s" index report
    | Ok (), Some (kind, path) -> Test.fail_reportf "case %d: a %s went out to %s" index kind path
    | Ok (), None -> List.exists (fun (_, body) -> contains (octets case.trace) body) (bodies ()) || Test.fail_reportf "case %d: the caller's trace id never reached a span" index
  in
  let token = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range 'A' 'Z'; char_range '0' '9' ]) (int_range 20 28)) in
  let case =
    Gen.(
      let* provider = oneof_list [ "github"; "google"; "microsoft"; "apple"; "sso" ] in
      let* user = int_range 100_000_000 999_999_999 in
      let* login = token and* name = token and* subject = token and* mailbox = token and* domain = token and* tenant = token and* object_id = token and* access = token in
      let* given = pair token token and* local = token and* client = token and* devices = pair token token in
      let* frames = list_size (int_range 1 4) token in
      let+ trace = string_size ~gen:(oneof_list [ '0'; '1'; '2'; '3'; '4'; '5'; '6'; '7'; '8'; '9'; 'a'; 'b'; 'c'; 'd'; 'e'; 'f' ]) (return 32) in
      {
        provider;
        person = { user; login; name; subject; email = mailbox ^ "@" ^ domain ^ ".test"; tenant; object_id; access };
        given;
        local;
        client;
        devices;
        frames;
        trace;
      })
  in
  let index = ref 0 in
  Pbt.run
    [
      Test.make ~name:"sign-ins, enrolments, sessions and relayed streams export spans with no secret the flow used" ~count:(Pbt.count 5)
        ~print:(fun case -> case.provider)
        (Gen.no_shrink case)
        (fun case ->
          incr index;
          flow !index case);
      Test.make ~name:"after it stops, no exported span, metric or log holds any of those secrets, and every signal went out" ~count:1 Gen.unit (fun () ->
          Telemetry.stop ();
          let sent path = List.exists (fun (to_, _) -> String.equal to_ path) (bodies ()) in
          let names =
            [
              "GET /sign-in/providers";
              "POST /sign-in/start";
              "/sign-in/callback/:provider";
              "sign_in.callback";
              "sign_in.identify";
              "sign_in.poll";
              "device.enrol";
              "session.challenge";
              "session.prove";
              "relay.open";
              "relay.close";
              "store.sign_in";
              "teaide.cloud.request.duration";
              "teaide.cloud.store.duration";
              "teaide.cloud.sign_ins";
              "teaide.cloud.relay.bytes";
              "teaide.cloud.links";
              "teaide.cloud.relay.streams";
              "process.runtime.ocaml.gc.minor_allocated";
              "sign_in.signed";
              "sign_in.failed";
              "link.joined";
              "teaide-cloud";
              "pbt-telemetry";
            ]
          in
          ignore (Sys.command ("rm -rf " ^ Filename.quote scratch));
          match
            ( leaks !secrets,
              List.filter (fun path -> not (sent path)) [ "/v1/traces"; "/v1/metrics"; "/v1/logs" ],
              List.filter (fun name -> not (List.exists (fun (_, body) -> contains name body) (bodies ()))) names )
          with
          | Some (kind, path), _, _ -> Test.fail_reportf "a %s went out to %s" kind path
          | None, (_ :: _ as missing), _ -> Test.fail_reportf "nothing went to %s" (String.concat ", " missing)
          | None, [], (_ :: _ as missing) -> Test.fail_reportf "never exported: %s" (String.concat ", " missing)
          | None, [], [] -> true);
    ]
