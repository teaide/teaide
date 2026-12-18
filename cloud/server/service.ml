open Jsonkit.Primitives

type unavailable = { code : string; report : string } [@@deriving to_json]

(** An open [/link] socket, the lock that keeps its frames in order, and its device's name for the log. *)
type socket = { websocket : Dream.websocket; lock : Lwt_mutex.t; named : string }

let handler store (config : Config.t) budget ~idle =
  let hub = ref (Hub.empty budget) in
  let sign_ins = ref Sign_ins.empty in
  let sockets : (int, socket) Hashtbl.t = Hashtbl.create 16 in
  let open Lwt.Syntax in
  let reply ?(status = `OK) json = Dream.json ~status (Yojson.Safe.to_string json) in
  let refuse = function
    | `Store (Store.Unavailable report) -> reply ~status:`Internal_Server_Error (unavailable_to_json { code = "store_unavailable"; report } :> Yojson.Safe.t)
    | `Store (Store.Refused problem) | `Problem problem ->
        let status =
          match (problem : Cloud_wire.Problem.t) with
          | Unauthenticated | Challenge_unknown | Signature_invalid -> `Unauthorized
          | Local_off | Device_revoked -> `Forbidden
          | Device_unknown | Peer_offline _ | Provider_off _ | No_sso _ | Sign_in_unknown -> `Not_Found
          | Sign_in_expired -> `Gone
          | Sign_in_failed _ -> `Unauthorized
          | Device_name_taken _ -> `Conflict
          | Rate_limited _ -> `Too_Many_Requests
          | Stream_unknown _ | Stream_taken _ | Malformed _ -> `Bad_Request
        in
        reply ~status (Cloud_wire.Problem.to_json problem)
  in
  let answered to_json = function Ok value -> reply (to_json value) | Error failure -> refuse failure in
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
  let account_of = function Store.Owner (account : Cloud_wire.Account.t) -> account.id | Member member -> member.account in
  let held (link : Hub.link) socket = List.find_opt (fun found -> found == socket) (Option.to_list (Hashtbl.find_opt sockets (link :> int))) in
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
                 match outcome with `Delivered -> Lwt.return_unit | `Stuck | `Failed -> drop link socket "a send failed")
               (Hashtbl.find_opt sockets (link :> int))
           in
           match action with
           | Hub.Send { link; message } -> deliver link (fun websocket -> Dream.send websocket (Yojson.Safe.to_string (Cloud_wire.Link.Down.to_json message)))
           | Drop link -> deliver link (fun websocket -> Dream.close_websocket websocket))
         actions)
  and drop link socket reason =
    Option.fold ~none:Lwt.return_unit
      ~some:(fun _ ->
        Hashtbl.remove sockets (link :> int);
        Dream.log "link: %s dropped (%s)" socket.named reason;
        Lwt.async (fun () -> Lwt.catch (fun () -> Dream.close_websocket socket.websocket) (fun _ -> Lwt.return_unit));
        step (fun hub -> Hub.leave hub link))
      (held link socket)
  and step transition =
    let next, actions = transition !hub in
    hub := next;
    perform actions
  in
  let link (member : Member.t) =
    Dream.websocket (fun websocket ->
        let next, joined, actions = Hub.join !hub member in
        let socket = { websocket; lock = Lwt_mutex.create (); named = Cloud_wire.Name.to_string member.device.name } in
        hub := next;
        Hashtbl.replace sockets (joined :> int) socket;
        Dream.log "link: %s (%s) joined" socket.named (Cloud_wire.Device.Id.to_string member.device.id);
        let* () = perform actions in
        let rec listen () =
          let* heard = Lwt.pick [ Lwt.map (fun text -> `Heard text) (Lwt.protected (Dream.receive websocket)); Lwt.map (fun () -> `Idle) (Lwt_unix.sleep idle) ] in
          match heard with
          | `Idle -> drop joined socket (Printf.sprintf "silent for %.0f s" idle)
          | `Heard None -> drop joined socket "left"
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
                            Dream.log "relay: %s opens %s to %s" socket.named (Cloud_wire.Stream.Id.to_string stream) (Cloud_wire.Device.Id.to_string peer)
                        | Close { stream } -> Dream.log "relay: %s closes %s" socket.named (Cloud_wire.Stream.Id.to_string stream)
                        | Serve { origin; candidates } ->
                            Dream.log "link: %s serves its core (%s, %d direct candidates)" socket.named (Cloud_wire.Origin.to_string origin) (List.length candidates)
                        | Frame _ -> ());
                        step (fun hub -> Hub.hear hub ~now:(Unix.gettimeofday ()) joined message))
                      messages
              in
              let* () = perform [ Hub.Send { link = joined; message = Taken } ] in
              Option.fold ~none:Lwt.return_unit ~some:(fun _ -> listen ()) (held joined socket)
        in
        listen ())
  in
  Dream.router
    [
      Dream.get "/" (fun _ ->
          Dream.html
            "<!doctype html><title>TeaIDE cloud</title><p>TeaIDE cloud: accounts and their devices, rendezvous and a relay. Sign in from TeaIDE.</p>");
      Dream.post "/signin" (fun request ->
          let* asked = body request Cloud_wire.Sign_in.of_json in
          answered Cloud_wire.Sign_in.answer_to_json
            (Result.bind asked (fun (asked : Cloud_wire.Sign_in.t) ->
                 match config.local with
                 | No_local -> Error (`Problem Cloud_wire.Problem.Local_off)
                 | Local_offered -> Store.sign_in store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets (Dev asked.name) ~name:asked.name)));
      Dream.get "/sign-in/providers" (fun _ -> reply (Cloud_wire.Pending.offer_to_json (Config.offer config)));
      Dream.post "/sign-in/start" (fun request ->
          let* asked = body request Cloud_wire.Pending.way_of_json in
          answered Cloud_wire.Pending.started_to_json
            (Result.bind asked (fun way ->
                 Result.map
                   (fun _ ->
                     let next, pending, poll = Sign_ins.start !sign_ins ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets way in
                     sign_ins := next;
                     Dream.log "sign-in: %s started" (Sign_ins.Page.to_string pending.page);
                     {
                       Cloud_wire.Pending.code = pending.code;
                       page = config.base ^ "/sign-in/" ^ Sign_ins.Page.to_string pending.page;
                       poll;
                       left = int_of_float Cloud_wire.Pending.lifetime;
                     })
                   (Flow.target config way))));
      Dream.post "/sign-in/poll" (fun request ->
          let* asked = body request Cloud_wire.Pending.poll_of_json in
          answered Cloud_wire.Pending.polled_to_json
            (Result.bind asked (fun poll ->
                 let next, polled = Sign_ins.poll !sign_ins ~now:(Unix.gettimeofday ()) poll in
                 sign_ins := next;
                 polled)));
      Dream.post "/sign-in/cancel" (fun request ->
          let* asked = body request Cloud_wire.Pending.poll_of_json in
          answered
            (fun () -> (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t))
            (Result.map (fun poll -> sign_ins := Sign_ins.cancel !sign_ins poll) asked));
      Dream.get "/sign-in/:page" (fun request ->
          let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
          match Option.to_result ~none:(`Problem Cloud_wire.Problem.Sign_in_unknown) (Sign_ins.Page.of_string (Dream.param request "page")) |> Fun.flip Result.bind (Sign_ins.shown !sign_ins ~now:(Unix.gettimeofday ())) with
          | Ok { step = Shown | Sent _; code; way; page; _ } ->
              html (Pages.waiting ~code ~way ~continue:(config.base ^ "/sign-in/" ^ Sign_ins.Page.to_string page ^ "/continue"))
          | Ok { step = Signed _; _ } -> html Pages.signed
          | Ok { step = Failed report; _ } -> html (Pages.failed report)
          | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
          | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown);
      Dream.get "/sign-in/:page/continue" (fun request ->
          let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
          match
            Result.bind
              (Option.to_result ~none:(`Problem Cloud_wire.Problem.Sign_in_unknown) (Sign_ins.Page.of_string (Dream.param request "page")))
              (Sign_ins.send !sign_ins ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets)
          with
          | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
          | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown
          | Ok (next, pending, sent) -> (
              sign_ins := next;
              let* sending = Result.fold ~ok:(fun target -> Flow.authorize config pending.way target sent) ~error:(fun _ -> Lwt.return_error "this way of signing in is off on this server") (Flow.target config pending.way) in
              match sending with
              | Ok url -> Dream.respond ~status:`See_Other ~headers:[ ("Location", url); ("Cache-Control", "no-store") ] ""
              | Error report ->
                  sign_ins := Sign_ins.settle !sign_ins pending.page (Failed report);
                  html ~status:`Bad_Gateway (Pages.failed report)));
      (let callback request ~fields =
         let html ?(status = `OK) text = Dream.html ~status ~headers:[ ("Cache-Control", "no-store") ] text in
         let field name = List.assoc_opt name fields in
         let now = Unix.gettimeofday () in
         match Sign_ins.returned !sign_ins ~now ~state:(Option.value ~default:"" (field "state")) with
         | Error (`Problem Cloud_wire.Problem.Sign_in_expired) -> html ~status:`Gone Pages.expired
         | Error (`Problem _) -> html ~status:`Not_Found Pages.unknown
         | Ok (next, pending, sent) -> (
             sign_ins := next;
             let failed report =
               Dream.log "sign-in: %s failed (%s)" (Sign_ins.Page.to_string pending.page) report;
               sign_ins := Sign_ins.settle !sign_ins pending.page (Failed report);
               html ~status:`Unauthorized (Pages.failed report)
             in
             let came =
               match pending.way with Cloud_wire.Pending.With provider -> Cloud_wire.Provider.to_string provider | At_work _ -> "sso"
             in
             match (String.equal came (Dream.param request "provider"), field "code", field "error", Flow.target config pending.way) with
             | false, _, _, _ -> failed "the provider's answer came back to another provider's address"
             | true, _, Some error, _ -> failed ("the provider said " ^ error)
             | true, None, None, _ -> failed "the provider sent no code"
             | true, Some _, None, Error _ -> failed "this way of signing in is off on this server"
             | true, Some code, None, Ok target -> (
                 let* identified = Flow.identify config pending.way target sent ~code ~apple_user:(field "user") ~now in
                 match Result.bind identified (fun (identity, name) ->
                     Result.map_error (function `Store (Store.Unavailable report) -> report | `Store (Store.Refused problem) -> Cloud_wire.Problem.code problem)
                       (Store.sign_in store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets identity ~name)) with
                 | Error report -> failed report
                 | Ok answer ->
                     Dream.log "sign-in: %s signed in %s with %s" (Sign_ins.Page.to_string pending.page) (Cloud_wire.Account.Id.to_string answer.account.id) (Cloud_wire.Via.to_string answer.via);
                     sign_ins := Sign_ins.settle !sign_ins pending.page (Signed answer);
                     html Pages.signed))
       in
       Dream.scope "/sign-in/callback" []
         [
           Dream.get "/:provider" (fun request -> callback request ~fields:(Dream.all_queries request));
           Dream.post "/:provider" (fun request ->
               let* form = Dream.form ~csrf:false request in
               match form with
               | `Ok fields -> callback request ~fields
               | _ -> Dream.html ~status:`Bad_Request (Pages.failed "the provider's answer did not read"));
         ]);
      Dream.post "/devices" (fun request ->
          let* asked = body request Cloud_wire.Enrol.of_json in
          answered Cloud_wire.Device.to_json
            (Result.bind (principal request) (function
              | Store.Owner account -> Result.bind asked (Store.enrol store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets account)
              | Member _ -> Error (`Problem Cloud_wire.Problem.Unauthenticated))));
      Dream.get "/devices" (fun request ->
          answered
            Cloud_wire.Device.list_to_json
            (Result.bind (principal request) (fun principal -> Store.devices store (account_of principal))));
      Dream.post "/devices/:device/revoke" (fun request ->
          match
            Result.bind (principal request) (fun principal ->
                Option.fold ~none:(Error (`Problem Cloud_wire.Problem.Device_unknown))
                  ~some:(fun device -> Store.revoke store ~now:(Unix.gettimeofday ()) (account_of principal) device)
                  (Cloud_wire.Device.Id.of_string (Dream.param request "device")))
          with
          | Error failure -> refuse failure
          | Ok device ->
              Dream.log "devices: %s revoked" (Cloud_wire.Device.Id.to_string device);
              Lwt.async (fun () -> step (fun hub -> Hub.revoked hub device));
              reply (Cloud_wire.Device.revoked_to_json device));
      Dream.post "/challenge" (fun request ->
          let* asked = body request Cloud_wire.Challenge.request_of_json in
          answered
            Cloud_wire.Challenge.issued_to_json
            (Result.bind asked (fun (asked : Cloud_wire.Challenge.request) -> Store.challenge store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets asked.device)));
      Dream.post "/session" (fun request ->
          let* proof = body request Cloud_wire.Proof.of_json in
          answered Cloud_wire.Proof.answer_to_json (Result.bind proof (Store.prove store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets)));
      Dream.get "/link" (fun request ->
          match principal request with
          | Ok (Store.Member member) -> link member
          | Ok (Owner _) -> refuse (`Problem Cloud_wire.Problem.Unauthenticated)
          | Error failure -> refuse failure);
    ]
