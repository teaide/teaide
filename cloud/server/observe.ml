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
      :: ("http.response.status_code", `Int (Status.code status))
      :: Option.fold ~none:[] ~some:(fun route -> [ ("http.route", `String route) ]) (Dream.field request routed))
  in
  Lwt.try_bind
    (fun () -> handler request)
    (fun response ->
      recorded (Status.of_code (Dream.status_to_int (Dream.status response)));
      Lwt.return response)
    (fun failure ->
      recorded (Status.of_named Internal_error);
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
          let status = Status.of_code (Dream.status_to_int (Dream.status response)) in
          Telemetry.Span.set span [ ("http.response.status_code", `Int (Status.code status)) ];
          ignore
            (Telemetry.Span.outcome span Fun.id
               (match Status.kind status with
               | Server_error -> Error (Printf.sprintf "status %d" (Status.code status))
               | Informational | Successful | Redirection | Client_error | Nonstandard -> Ok ()));
          response)
        (handler request))

type failure =
  | Crossed [@name "crossed"]
  | Provider_refused [@name "provider_refused"]
  | No_code [@name "no_code"]
  | Way_off [@name "way_off"]
  | Provider_unreachable [@name "provider_unreachable"]
  | Unverified [@name "unverified"]
  | Store_failed [@name "store_failed"]
[@@deriving to_json] [@@compact_variants]

type milestone = Started | Signed of Cloud_wire.Account.Id.t | Failed of failure

let way = function
  | Cloud_wire.Pending.With provider -> ("teaide.cloud.provider", `String (Cloud_wire.Provider.to_string provider))
  | At_work _ -> ("teaide.cloud.provider", `String "sso")

let account id = ("teaide.cloud.account", `String (Cloud_wire.Account.Id.to_string id))
let device id = ("teaide.cloud.device", `String (Cloud_wire.Device.Id.to_string id))
let kind kind = ("teaide.cloud.device.kind", `String (Cloud_wire.Kind.to_string kind))
let back (towards : Cloud_wire.Pending.back) = kind (match towards with Core -> Computer | App -> Phone)

let sign_in asked towards milestone =
  let stage, said, extra =
    match milestone with
    | Started -> ("started", Telemetry.Log.Info, [])
    | Signed id -> ("signed", Info, [ account id ])
    | Failed failure ->
        ( "failed",
          Warning,
          [
            ( "teaide.cloud.sign_in.failure",
              `String (Derived.Word.said failure_to_json failure) );
          ] )
  in
  Telemetry.Metric.add Cloud_sign_ins 1 [ way asked; back towards; ("teaide.cloud.sign_in.stage", `String stage) ];
  Telemetry.Log.write said ("sign_in." ^ stage) (way asked :: back towards :: extra)

let polled (answer : Cloud_wire.Pending.polled) = ("teaide.cloud.sign_in.polled", `String (match answer with Waiting -> "waiting" | Signed _ -> "signed"))

let stored operation work =
  let named = ("teaide.cloud.store.operation", `String operation) in
  Telemetry.Span.run ~measure:{ histogram = Cloud_store; attributes = [ named ] } Nested ("store." ^ operation) [ named ] work

type parting = Left [@name "left"] | Silent [@name "silent"] | Send_failed [@name "send_failed"] [@@deriving to_json] [@@compact_variants]

let member_attributes (member : Member.t) = account member.account :: device member.device.id :: Option.to_list (Option.map kind member.device.kind)

let joined member ~links =
  Telemetry.Metric.set Cloud_links links [];
  Telemetry.Log.write Info "link.joined" (member_attributes member)

let parted member parting ~links =
  Telemetry.Metric.set Cloud_links links [];
  Telemetry.Log.write Info "link.parted"
    (("teaide.cloud.link.parting", `String (Derived.Word.said parting_to_json parting)) :: member_attributes member)

let heard member (message : Cloud_wire.Link.Up.t) hear hub =
  let kind = Cloud_wire.Link.Up.said message in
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
