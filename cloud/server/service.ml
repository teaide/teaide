open Jsonkit.Primitives

type unavailable = { code : string; report : string } [@@deriving to_json]

(** An open [/link] socket, the lock that keeps its frames in order, and whose it is. *)
type socket = { websocket : Dream.websocket; lock : Lwt_mutex.t; party : Hub.party }

type limits = { relay : Limit.budget; callers : Gate.limits; pending : int }

let launch =
  {
    relay = { rate = 4. *. 1048576.; burst = 16. *. 1048576. };
    callers = { starting = Limit.every (Duration.of_seconds 3.) ~burst:20; asking = Limit.every (Duration.of_ms 250) ~burst:120; clients = 16384 };
    pending = 10000;
  }

let handler store (config : Config.t) limits ~idle =
  let hub = ref (Hub.empty limits.relay) in
  let sign_ins = ref (Sign_ins.empty ~most:limits.pending) in
  let gate = ref (Gate.empty limits.callers) in
  let sockets : (int, socket) Hashtbl.t = Hashtbl.create 16 in
  let open Lwt.Syntax in
  let reply ?(status = `OK) ?(headers = []) json = Dream.json ~status ~headers (Yojson.Safe.to_string json) in
  let refuse failure =
    let named status = Dream.int_to_status (Status.code (Status.of_named status)) in
    match failure with
    | `Store (Store.Unavailable report) -> reply ~status:(named Internal_error) (unavailable_to_json { code = "store_unavailable"; report } :> Yojson.Safe.t)
    | `Store (Store.Refused problem) | `Problem problem ->
        let waits retry_after = [ ("Retry-After", string_of_int (max 1 (Float.to_int (Float.ceil retry_after)))) ] in
        let status, headers =
          match (problem : Cloud_wire.Problem.t) with
          | Unauthenticated | Challenge_unknown | Signature_invalid -> (named Unauthorized, [])
          | Local_off | Device_revoked | Not_admin | Outside_company _ -> (named Forbidden, [])
          | Sign_in_stale -> (named Unauthorized, [])
          | No_company | Pass_unknown -> (named Not_found, [])
          | Device_unknown | Peer_offline _ | Provider_off _ | No_sso _ | Sign_in_unknown -> (named Not_found, [])
          | Sign_in_expired -> (named Gone, [])
          | Sign_in_failed _ -> (named Unauthorized, [])
          | Device_name_taken _ | Domain_taken _ -> (`Conflict, [])
          | Rate_limited { retry_after } -> (named Too_many_requests, waits retry_after)
          | Sign_ins_full { retry_after } -> (named Unavailable, waits retry_after)
          | Stream_unknown _ | Stream_taken _ | Malformed _ -> (named Bad_request, [])
          | Door_closed -> (named Unauthorized, [])
          | Streams_full -> (named Too_many_requests, [])
        in
        reply ~status ~headers (Cloud_wire.Problem.to_json problem)
  in
  let anyone kind handler request =
    let next, verdict =
      Gate.take !gate ~now:(Unix.gettimeofday ()) (Gate.client ~peer:(Dream.client request) ~forwarded:(Dream.header request "X-Forwarded-For")) kind
    in
    gate := next;
    match verdict with
    | Admitted -> handler request
    | Refused { retry_after } -> refuse (`Problem (Cloud_wire.Problem.Rate_limited { retry_after = Duration.to_seconds retry_after }))
  in
  let answered to_json = function Ok value -> reply (to_json value) | Error failure -> refuse failure in
  let code = function
    | `Problem problem | `Store (Store.Refused problem) -> Cloud_wire.Problem.code problem
    | `Store (Store.Unavailable _) -> "store_unavailable"
  in
  let body request read =
    let* text = Dream.body request in
    Lwt.return
      (match Yojson.Safe.from_string text with
      | exception Yojson.Json_error _ -> Error (`Problem (Cloud_wire.Problem.Malformed { at = "body"; expected = "JSON" }))
      | json -> Result.map_error (fun (`Cloud_wire error) -> `Problem (Cloud_wire.Problem.Malformed error)) (read json))
  in
  let principal request =
    Option.fold ~none:(Error (`Problem Cloud_wire.Problem.Unauthenticated))
      ~some:(fun bearer -> Store.principal store ~now:(Unix.gettimeofday ()) bearer)
      (Option.bind (Dream.header request "Authorization") Cloud_wire.Session.of_authorization)
  in
  let app_origin = Option.map Cloud_wire.Origin.to_string config.app in
  let from_app request = Option.bind (Dream.header request "Origin") (fun sent -> Option.bind app_origin (fun app -> match String.equal sent app with true -> Some app | false -> None)) in
  let after (pending : Sign_ins.pending) page =
    match (pending.back, app_origin) with
    | App, Some app -> Dream.respond ~status:`See_Other ~headers:[ ("Location", app ^ "/#signed"); ("Cache-Control", "no-store") ] ""
    | (App | Core), _ -> page ()
  in
  let account_of = function Store.Owner (account : Cloud_wire.Account.t) -> account.id | Member member -> member.account in
  let held (link : Hub.link) socket = List.find_opt (fun found -> found == socket) (Option.to_list (Hashtbl.find_opt sockets (link :> int))) in
  let paying = function Hub.Device member | Guest { host = member; _ } -> member in
  let named = function
    | Hub.Device (member : Member.t) -> Cloud_wire.Name.to_string member.device.name
    | Guest { host; _ } -> "a guest of " ^ Cloud_wire.Name.to_string host.device.name
  in
  let rec perform actions =
    Lwt.join
      (List.map
         (fun action ->
           let deliver (link : Hub.link) run =
             Option.fold ~none:Lwt.return_unit
               ~some:(fun socket ->
                 let* outcome =
                   Lwt_mutex.with_lock socket.lock (fun () ->
                       Lwt.catch
                         (fun () -> Lwt.pick [ Lwt.map (fun () -> `Delivered) (run socket.websocket); Lwt.map (fun () -> `Stuck) (Lwt_unix.sleep 10.) ])
                         (fun _ -> Lwt.return `Failed))
                 in
                 match outcome with `Delivered -> Lwt.return_unit | `Stuck | `Failed -> drop link socket Observe.Send_failed)
               (Hashtbl.find_opt sockets (link :> int))
           in
           match action with
           | Hub.Send { link; message } -> deliver link (fun websocket -> Dream.send websocket (Yojson.Safe.to_string (Cloud_wire.Link.Down.to_json message)))
           | Drop link -> deliver link (fun websocket -> Dream.close_websocket websocket))
         actions)
  and drop link socket parting =
    Option.fold ~none:Lwt.return_unit
      ~some:(fun _ ->
        Hashtbl.remove sockets (link :> int);
        Dream.log "link: %s dropped (%s)" (named socket.party)
          (match parting with Observe.Left -> "left" | Silent -> Printf.sprintf "silent for %.0f s" idle | Send_failed -> "a send failed");
        Observe.parted (paying socket.party) parting ~links:(Hashtbl.length sockets);
        Lwt.async (fun () -> Lwt.catch (fun () -> Dream.close_websocket socket.websocket) (fun _ -> Lwt.return_unit));
        step (fun hub -> Hub.leave hub link))
      (held link socket)
  and step transition =
    let next, actions = transition !hub in
    hub := next;
    Telemetry.Metric.set Cloud_streams (Hub.streams next) [];
    perform actions
  in
  let link joining headers =
    Dream.websocket ~headers (fun websocket ->
        match joining !hub with
        | None -> Dream.close_websocket websocket
        | Some (next, (joined : Hub.link), party, actions) ->
        let socket = { websocket; lock = Lwt_mutex.create (); party } in
        let named = named party in
        let member = paying party in
        hub := next;
        Hashtbl.replace sockets (joined :> int) socket;
        Dream.log "link: %s (%s) joined" named (Cloud_wire.Device.Id.to_string member.device.id);
        Observe.joined member ~links:(Hashtbl.length sockets);
        let* () = perform actions in
        let rec listen () =
          let* heard = Lwt.pick [ Lwt.map (fun text -> `Heard text) (Lwt.protected (Dream.receive websocket)); Lwt.map (fun () -> `Idle) (Lwt_unix.sleep idle) ] in
          match heard with
          | `Idle -> drop joined socket Observe.Silent
          | `Heard None -> drop joined socket Observe.Left
          | `Heard (Some text) ->
              let* () =
                match
                  Result.bind
                    (try Ok (Yojson.Safe.from_string text) with Yojson.Json_error _ -> Error (`Cloud_wire { Cloud_wire.Decode.at = "batch"; expected = "JSON" }))
                    Cloud_wire.Link.Up.batch_of_json
                with
                | Error (`Cloud_wire error) -> perform [ Hub.Send { link = joined; message = Refused (Malformed error) } ]
                | Ok messages ->
                    Lwt_list.iter_s
                      (fun (message : Cloud_wire.Link.Up.t) ->
                        (match message with
                        | Open { stream; peer } ->
                            Dream.log "relay: %s opens %s to %s" named (Cloud_wire.Stream.Id.to_string stream) (Cloud_wire.Device.Id.to_string peer)
                        | Close { stream } -> Dream.log "relay: %s closes %s" named (Cloud_wire.Stream.Id.to_string stream)
                        | Serve { origin; candidates; doors } ->
                            Dream.log "link: %s serves its core (%s, %d direct candidates, %d doors)" named (Cloud_wire.Origin.to_string origin) (List.length candidates) (List.length doors)
                        | Frame _ -> ());
                        step (Observe.heard member message (fun hub -> Hub.hear hub ~now:(Unix.gettimeofday ()) joined message)))
                      messages
              in
              let* () = perform [ Hub.Send { link = joined; message = Taken } ] in
              Option.fold ~none:Lwt.return_unit ~some:(fun _ -> listen ()) (held joined socket)
        in
        listen ())
  in
  let callback request ~fields =
    let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
    let field name = List.assoc_opt name fields in
    let now = Unix.gettimeofday () in
    Telemetry.Span.lwt Nested "sign_in.callback" [] (fun span ->
        match Telemetry.Span.outcome span code (Sign_ins.returned !sign_ins ~now ~state:(Option.value ~default:"" (field "state"))) with
        | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
        | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown
        | Ok (next, pending, sent) -> (
            sign_ins := next;
            Telemetry.Span.set span [ Observe.way pending.way; Observe.back pending.back ];
            let failed failure report =
              Dream.log "sign-in: %s failed (%s)" (Sign_ins.Page.to_string pending.page) report;
              Observe.sign_in pending.way pending.back (Failed failure);
              ignore (Telemetry.Span.outcome span Fun.id (Error "sign_in_failed"));
              sign_ins := Sign_ins.settle !sign_ins pending.page (Failed report);
              html ~status:`Unauthorized (Pages.failed report)
            in
            let came =
              match pending.way with Cloud_wire.Pending.With provider -> Cloud_wire.Provider.to_string provider | At_work _ -> "sso"
            in
            match (String.equal came (Dream.param request "provider"), field "code", field "error", Flow.target config pending.way) with
            | false, _, _, _ -> failed Crossed "the provider's answer came back to another provider's address"
            | true, _, Some error, _ -> failed Provider_refused ("the provider said " ^ error)
            | true, None, None, _ -> failed No_code "the provider sent no code"
            | true, Some _, None, Error _ -> failed Way_off "this way of signing in is off on this server"
            | true, Some code, None, Ok target -> (
                let* identified =
                  Telemetry.Span.lwt Nested "sign_in.identify" [ Observe.way pending.way; Observe.back pending.back ] (fun identify ->
                      Lwt.map
                        (Telemetry.Span.outcome identify (fun _ -> "unverified"))
                        (Flow.identify config pending.way target sent ~code ~apple_user:(field "user") ~now))
                in
                match
                  Result.bind
                    (Result.map_error (fun report -> (Observe.Unverified, report)) identified)
                    (fun ({ identity; name; mail } : Flow.identified) ->
                      Result.map_error
                        (fun (`Store failure) -> (Observe.Store_failed, match failure with Store.Unavailable report -> report | Refused problem -> Cloud_wire.Problem.code problem))
                        (Store.sign_in store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets ?mail identity ~name))
                with
                | Error (failure, report) -> failed failure report
                | Ok answer ->
                    Dream.log "sign-in: %s signed in %s with %s" (Sign_ins.Page.to_string pending.page) (Cloud_wire.Account.Id.to_string answer.account.id) (Cloud_wire.Via.to_string answer.via);
                    Observe.sign_in pending.way pending.back (Signed answer.account.id);
                    sign_ins := Sign_ins.settle !sign_ins pending.page (Signed answer);
                    after pending (fun () -> html Pages.signed))))
  in
  let settled_way (way, back) =
    match way with
    | Cloud_wire.Pending.With _ -> Ok (way, None, back)
    | At_work email -> (
        match Config.company config email with
        | Some _ -> Ok (way, None, back)
        | None ->
            Result.map
              (Option.fold ~none:(way, None, back) ~some:(fun provider -> (Cloud_wire.Pending.With provider, Some email, back)))
              (Store.provider_at store (Cloud_wire.Email.domain email)))
  in
  let owned request run =
    Result.bind (principal request) (function Store.Owner account -> run account.id | Member _ -> Error (`Problem Cloud_wire.Problem.Unauthenticated))
  in
  let looked account before =
    match Store.due store ~before account with
    | Error failure -> Lwt.return_error failure
    | Ok None -> Lwt.return (Store.company store account)
    | Ok (Some { domain; record }) ->
        let+ records = Telemetry.Span.lwt Nested "company.look" [] (fun _ -> Directory.look config domain) in
        Store.looked store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets account
          (match records with
          | Ok records -> Directory.proven domain ~record records
          | Error (`Directory report) ->
              Dream.log "company: a domain could not be looked at (%s)" report;
              None)
  in
  let get path handler = Dream.get path (Observe.route path handler) in
  let post path handler = Dream.post path (Observe.route path handler) in
  let shared handler request =
    match (from_app request, Dream.method_ request) with
    | Some app, `OPTIONS ->
        Dream.respond ~status:`No_Content
          ~headers:
            [
              ("Access-Control-Allow-Origin", app);
              ("Access-Control-Allow-Methods", "GET, POST");
              ("Access-Control-Allow-Headers", "Authorization, Content-Type");
              ("Access-Control-Max-Age", "600");
              ("Vary", "Origin");
            ]
          ""
    | Some app, _ ->
        let* response = handler request in
        Dream.add_header response "Access-Control-Allow-Origin" app;
        Dream.add_header response "Vary" "Origin";
        Lwt.return response
    | None, _ -> handler request
  in
  Observe.requests
  @@ shared
  @@ Dream.router
    [
      get "/" (anyone Asking (fun _ ->
          Dream.html
            "<!doctype html><title>TeaIDE cloud</title><p>TeaIDE cloud: accounts and their devices, rendezvous and a relay. Sign in from TeaIDE.</p>"));
      post "/signin" (anyone Starting (fun request ->
          let* asked = body request Cloud_wire.Sign_in.of_json in
          answered Cloud_wire.Sign_in.answer_to_json
            (Result.bind asked (fun (asked : Cloud_wire.Sign_in.t) ->
                 match config.local with
                 | No_local -> Error (`Problem Cloud_wire.Problem.Local_off)
                 | Local_offered -> Store.sign_in store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets (Dev asked.name) ~name:asked.name))));
      get "/sign-in/providers" (anyone Asking (fun _ -> reply (Cloud_wire.Pending.offer_to_json (Config.offer config))));
      post "/sign-in/start" (anyone Starting (fun request ->
          let* asked = body request Cloud_wire.Pending.started_way_of_json in
          answered Cloud_wire.Pending.started_to_json
            (Result.bind (Result.bind asked settled_way) (fun (way, hint, back) ->
                 Telemetry.Span.run Nested "sign_in.start" [ Observe.way way; Observe.back back ] (fun span ->
                     Telemetry.Span.outcome span code
                       (Result.map
                          (fun (next, (pending : Sign_ins.pending), poll) ->
                            sign_ins := next;
                            Dream.log "sign-in: %s started" (Sign_ins.Page.to_string pending.page);
                            Observe.sign_in way back Started;
                            {
                              Cloud_wire.Pending.code = pending.code;
                              page = config.base ^ "/sign-in/" ^ Sign_ins.Page.to_string pending.page;
                              poll;
                              left = int_of_float Cloud_wire.Pending.lifetime;
                            })
                          (Result.bind (Flow.target config way) (fun _ ->
                               Sign_ins.start !sign_ins ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets ~back ?hint way))))))));
      post "/sign-in/poll" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Pending.poll_of_json in
          answered Cloud_wire.Pending.polled_to_json
            (Result.bind asked (fun poll ->
                 Telemetry.Span.run Nested "sign_in.poll" [] (fun span ->
                     let next, polled = Sign_ins.poll !sign_ins ~now:(Unix.gettimeofday ()) poll in
                     sign_ins := next;
                     Result.iter (fun answer -> Telemetry.Span.set span [ Observe.polled answer ]) polled;
                     Telemetry.Span.outcome span code polled)))));
      post "/sign-in/cancel" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Pending.poll_of_json in
          answered
            (fun () -> (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t))
            (Result.map (fun poll -> sign_ins := Sign_ins.cancel !sign_ins poll) asked)));
      get "/sign-in/:page" (anyone Asking (fun request ->
          let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
          match Option.to_result ~none:(`Problem Cloud_wire.Problem.Sign_in_unknown) (Sign_ins.Page.of_string (Dream.param request "page")) |> Fun.flip Result.bind (Sign_ins.shown !sign_ins ~now:(Unix.gettimeofday ())) with
          | Ok { step = Shown | Sent _; code; way; page; _ } ->
              html (Pages.waiting ~code ~way ~continue:(config.base ^ "/sign-in/" ^ Sign_ins.Page.to_string page ^ "/continue"))
          | Ok ({ step = Signed _; _ } as pending) -> after pending (fun () -> html Pages.signed)
          | Ok { step = Failed report; _ } -> html (Pages.failed report)
          | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
          | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown));
      get "/sign-in/:page/continue" (anyone Asking (fun request ->
          let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
          Telemetry.Span.lwt Nested "sign_in.continue" [] (fun span ->
              match
                Telemetry.Span.outcome span code
                  (Result.bind
                     (Option.to_result ~none:(`Problem Cloud_wire.Problem.Sign_in_unknown) (Sign_ins.Page.of_string (Dream.param request "page")))
                     (Sign_ins.send !sign_ins ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets))
              with
              | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
              | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown
              | Ok (next, pending, sent) -> (
                  sign_ins := next;
                  Telemetry.Span.set span [ Observe.way pending.way; Observe.back pending.back ];
                  let* sending =
                    Result.fold
                      ~ok:(fun target -> Lwt.map (Result.map_error (fun report -> (Observe.Provider_unreachable, report))) (Flow.authorize config ~hint:pending.hint pending.way target sent))
                      ~error:(fun _ -> Lwt.return_error (Observe.Way_off, "this way of signing in is off on this server"))
                      (Flow.target config pending.way)
                  in
                  match sending with
                  | Ok url -> Dream.respond ~status:`See_Other ~headers:[ ("Location", url); ("Cache-Control", "no-store") ] ""
                  | Error (failure, report) ->
                      Observe.sign_in pending.way pending.back (Failed failure);
                      ignore (Telemetry.Span.outcome span Fun.id (Error "sign_in_failed"));
                      sign_ins := Sign_ins.settle !sign_ins pending.page (Failed report);
                      html ~status:`Bad_Gateway (Pages.failed report)))));
      get "/sign-in/callback/:provider" (anyone Asking (fun request -> callback request ~fields:(Dream.all_queries request)));
      post "/sign-in/callback/:provider" (anyone Asking (fun request ->
          let* form = Dream.form ~csrf:false request in
          match form with
          | `Ok fields -> callback request ~fields
          | _ -> Dream.html ~status:`Bad_Request (Pages.failed "the provider's answer did not read")));
      get "/company" (anyone Asking (fun request ->
          let* standing =
            match principal request with
            | Error failure -> Lwt.return_error failure
            | Ok principal -> looked (account_of principal) (Unix.gettimeofday () -. 60.)
          in
          answered Cloud_wire.Company.standing_to_json standing));
      post "/company" (anyone Starting (fun request ->
          let* asked = body request Cloud_wire.Company.founding_of_json in
          answered Cloud_wire.Company.standing_to_json
            (owned request (fun account -> Result.bind asked (Store.found store ~random:Cloud_seal.Entropy.octets account)))));
      post "/company/check" (anyone Starting (fun request ->
          let* standing = Result.fold (owned request Result.ok) ~error:Lwt.return_error ~ok:(fun account -> looked account (Unix.gettimeofday ())) in
          answered Cloud_wire.Company.standing_to_json standing));
      post "/company/rule" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Company.rule_of_json in
          answered Cloud_wire.Company.standing_to_json (owned request (fun account -> Result.bind asked (Store.rule store account)))));
      post "/company/admins" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Company.admin_of_json in
          answered Cloud_wire.Company.standing_to_json
            (owned request (fun account -> Result.bind asked (Store.add_admin store ~now:(Unix.gettimeofday ()) account)))));
      post "/pass" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Pass.wanted_of_json in
          answered Cloud_wire.Pass.to_json
            (owned request (fun account -> Result.bind asked (Store.pass store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets account)))));
      post "/pass/read" (anyone Asking (fun request ->
          let* asked = body request Cloud_wire.Pass.of_json in
          answered Cloud_wire.Pass.held_to_json
            (owned request (fun _ -> Result.bind asked (Store.pass_held store ~now:(Unix.gettimeofday ()))))));
      post "/devices" (fun request ->
          let* asked = body request Cloud_wire.Enrol.of_json in
          answered Cloud_wire.Device.to_json
            (Telemetry.Span.run Nested "device.enrol" [] (fun span ->
                 Result.iter (fun (enrolling : Cloud_wire.Enrol.t) -> Telemetry.Span.set span (Option.to_list (Option.map Observe.kind enrolling.kind))) asked;
                 let enrolled =
                   Result.bind (principal request) (function
                     | Store.Owner account ->
                         Telemetry.Span.set span [ Observe.account account.id ];
                         Result.bind asked (Store.enrol store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets account)
                     | Member _ -> Error (`Problem Cloud_wire.Problem.Unauthenticated))
                 in
                 Result.iter (fun (device : Cloud_wire.Device.t) -> Telemetry.Span.set span [ Observe.device device.id ]) enrolled;
                 Telemetry.Span.outcome span code enrolled)));
      get "/devices" (fun request ->
          answered
            Cloud_wire.Device.list_to_json
            (Result.bind (principal request) (fun principal -> Store.devices store (account_of principal))));
      post "/devices/:device/revoke" (fun request ->
          match
            Result.bind (principal request) (fun principal ->
                Option.fold ~none:(Error (`Problem Cloud_wire.Problem.Device_unknown))
                  ~some:(fun device -> Store.revoke store ~now:(Unix.gettimeofday ()) (account_of principal) device)
                  (Cloud_wire.Device.Id.of_string (Dream.param request "device")))
          with
          | Error failure -> refuse failure
          | Ok device ->
              Dream.log "devices: %s revoked" (Cloud_wire.Device.Id.to_string device);
              Telemetry.Log.write Info "device.revoked" [ Observe.device device ];
              Lwt.async (fun () -> step (fun hub -> Hub.revoked hub device));
              reply (Cloud_wire.Device.revoked_to_json device));
      post "/challenge" (anyone Starting (fun request ->
          let* asked = body request Cloud_wire.Challenge.request_of_json in
          answered
            Cloud_wire.Challenge.issued_to_json
            (Result.bind asked (fun (asked : Cloud_wire.Challenge.request) ->
                 Telemetry.Span.run Nested "session.challenge" [ Observe.device asked.device ] (fun span ->
                     Telemetry.Span.outcome span code (Store.challenge store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets asked.device))))));
      post "/session" (anyone Asking (fun request ->
          let* proof = body request Cloud_wire.Proof.of_json in
          answered Cloud_wire.Proof.answer_to_json
            (Result.bind proof (fun (proof : Cloud_wire.Proof.t) ->
                 Telemetry.Span.run Nested "session.prove" [ Observe.device proof.device ] (fun span ->
                     Telemetry.Span.outcome span code (Store.prove store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets proof))))));
      get "/link" (fun request ->
          let offered = Option.fold ~none:[] ~some:(fun header -> List.map String.trim (String.split_on_char ',' header)) (Dream.header request "Sec-WebSocket-Protocol") in
          let carried =
            Option.map
              (fun session -> (Cloud_wire.Session.Device session, [ ("Sec-WebSocket-Protocol", Cloud_wire.Link.chosen) ]))
              (Option.bind (Cloud_wire.Link.offered offered) Cloud_wire.Session.device_of_string)
          in
          let admitted =
            Option.fold carried ~none:(principal request) ~some:(fun (bearer, _) -> Store.principal store ~now:(Unix.gettimeofday ()) bearer)
          in
          let joined member hub =
            let next, link, actions = Hub.join hub member in
            Some (next, link, Hub.Device member, actions)
          in
          let visited visit hub = Option.map (fun (next, link, party) -> (next, link, party, [])) (Hub.visit hub ~now:(Unix.gettimeofday ()) visit) in
          match (Option.map (fun _ -> from_app request) (Dream.header request "Origin"), Cloud_wire.Link.visiting offered, admitted) with
          | Some None, _, _ -> refuse (`Problem Cloud_wire.Problem.Unauthenticated)
          | (None | Some (Some _)), Some visit, _ ->
              anyone Asking
                (fun _ ->
                  Option.fold (visited visit !hub) ~none:(refuse (`Problem Cloud_wire.Problem.Unauthenticated)) ~some:(fun _ ->
                      link (visited visit) [ ("Sec-WebSocket-Protocol", Cloud_wire.Link.chosen) ]))
                request
          | (None | Some (Some _)), None, Ok (Store.Member member) -> link (joined member) (Option.fold ~none:[] ~some:snd carried)
          | (None | Some (Some _)), None, Ok (Owner _) -> refuse (`Problem Cloud_wire.Problem.Unauthenticated)
          | (None | Some (Some _)), None, Error failure -> refuse failure);
    ]
