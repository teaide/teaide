let routed : string Dream.field = Dream.new_field ()

let method_name request =
  match Dream.method_ request with
  | (`GET | `POST | `PUT | `DELETE | `HEAD | `CONNECT | `OPTIONS | `TRACE | `PATCH) as known -> Dream.method_to_string known
  | `Method _ -> "_OTHER"

let requests handler request =
  let counter = Mtime_clock.counter () in
  let recorded status =
    Telemetry.Metric.record Cloud_request
      (Mtime.Span.to_float_ns (Mtime_clock.count counter) /. 1e6)
      (("http.request.method", `String (method_name request))
      :: ("http.response.status_code", `Int status)
      :: Option.fold ~none:[] ~some:(fun route -> [ ("http.route", `String route) ]) (Dream.field request routed))
  in
  Lwt.try_bind
    (fun () -> handler request)
    (fun response ->
      recorded (Dream.status_to_int (Dream.status response));
      Lwt.return response)
    (fun failure ->
      recorded 500;
      Lwt.reraise failure)

let route template handler request =
  Dream.set_field request routed template;
  let method_ = method_name request in
  Telemetry.Span.lwt
    (Option.fold ~none:Telemetry.Span.Entry
       ~some:(fun context -> Telemetry.Span.Incoming context)
       (Option.bind (Dream.header request "traceparent") Telemetry.Context.of_traceparent))
    (method_ ^ " " ^ template)
    [ ("http.request.method", `String method_); ("http.route", `String template) ]
    (fun span ->
      Lwt.map
        (fun response ->
          let status = Dream.status_to_int (Dream.status response) in
          Telemetry.Span.set span [ ("http.response.status_code", `Int status) ];
          ignore (Telemetry.Span.outcome span Fun.id (if status >= 500 then Error (Printf.sprintf "status %d" status) else Ok ()));
          response)
        (handler request))

type failure = Crossed | Provider_refused | No_code | Way_off | Provider_unreachable | Unverified | Store_failed
type milestone = Started | Signed of Cloud_wire.Account.Id.t | Failed of failure

let way = function
  | Cloud_wire.Pending.With provider -> ("teaide.cloud.provider", `String (Cloud_wire.Provider.to_string provider))
  | At_work _ -> ("teaide.cloud.provider", `String "sso")

let account id = ("teaide.cloud.account", `String (Cloud_wire.Account.Id.to_string id))
let device id = ("teaide.cloud.device", `String (Cloud_wire.Device.Id.to_string id))

let sign_in asked milestone =
  let stage, said, extra =
    match milestone with
    | Started -> ("started", Telemetry.Log.Info, [])
    | Signed id -> ("signed", Info, [ account id ])
    | Failed failure ->
        ( "failed",
          Warning,
          [
            ( "teaide.cloud.sign_in.failure",
              `String
                (match failure with
                | Crossed -> "crossed"
                | Provider_refused -> "provider_refused"
                | No_code -> "no_code"
                | Way_off -> "way_off"
                | Provider_unreachable -> "provider_unreachable"
                | Unverified -> "unverified"
                | Store_failed -> "store_failed") );
          ] )
  in
  Telemetry.Metric.add Cloud_sign_ins 1 [ way asked; ("teaide.cloud.sign_in.stage", `String stage) ];
  Telemetry.Log.write said ("sign_in." ^ stage) (way asked :: extra)

let polled (answer : Cloud_wire.Pending.polled) = ("teaide.cloud.sign_in.polled", `String (match answer with Waiting -> "waiting" | Signed _ -> "signed"))

let stored operation work =
  let named = ("teaide.cloud.store.operation", `String operation) in
  Telemetry.Span.run ~measure:{ histogram = Cloud_store; attributes = [ named ] } Nested ("store." ^ operation) [ named ] work

type parting = Left | Silent | Send_failed

let member_attributes (member : Member.t) = [ account member.account; device member.device.id ]

let joined member ~links =
  Telemetry.Metric.set Cloud_links links [];
  Telemetry.Log.write Info "link.joined" (member_attributes member)

let parted member parting ~links =
  Telemetry.Metric.set Cloud_links links [];
  Telemetry.Log.write Info "link.parted"
    (("teaide.cloud.link.parting", `String (match parting with Left -> "left" | Silent -> "silent" | Send_failed -> "send_failed")) :: member_attributes member)

let heard member (message : Cloud_wire.Link.Up.t) hear hub =
  let kind = match message with Serve _ -> "serve" | Open _ -> "open" | Frame _ -> "frame" | Close _ -> "close" in
  let counted ((_, actions) as heard) =
    List.iter
      (function
        | Hub.Send { message = Frame { data; _ }; _ } -> Telemetry.Metric.add Cloud_relayed (String.length data) []
        | Send { message = Refused (Rate_limited _); _ } -> Telemetry.Metric.add Cloud_rate_limited 1 [ ("teaide.cloud.message", `String kind) ]
        | Send _ | Drop _ -> ())
      actions;
    heard
  in
  let traced name attributes =
    Telemetry.Span.run Entry name (member_attributes member @ attributes) (fun span ->
        let ((_, actions) as heard) = hear hub in
        ignore
          (Telemetry.Span.outcome span Cloud_wire.Problem.code
             (Option.fold ~none:(Ok ()) ~some:Result.error
                (List.find_map (function Hub.Send { message = Refused problem; _ } -> Some problem | Send _ | Drop _ -> None) actions)));
        heard)
  in
  counted
    (match message with
    | Open { peer; _ } -> traced "relay.open" [ ("teaide.cloud.peer", `String (Cloud_wire.Device.Id.to_string peer)) ]
    | Close _ -> traced "relay.close" []
    | Serve _ -> traced "link.serve" []
    | Frame _ -> hear hub)
