type urgency = Very_low | Low | Normal | High
type failure = Gone | Refused of { status : Status.t; reason : string } | Unreachable of string

let send vapid ~subject ~urgency ~ttl subscription text =
  match Message.encrypt subscription text with
  | Error refusal -> Lwt.return_error refusal
  | Ok body ->
      Lwt.map
        (function
          | Ok { Integration.Http.status = Named (Not_found | Gone); _ } -> Error (`Delivery Gone)
          | Ok { status; body; _ } -> (
              match Status.kind status with
              | Successful -> Ok ()
              | Informational | Redirection | Client_error | Server_error | Nonstandard -> Error (`Delivery (Refused { status; reason = body })))
          | Error (`Http (Integration.Http.Unreachable reason)) -> Error (`Delivery (Unreachable reason)))
        (Integration.Http.request
           ~headers:
             [
               Printf.sprintf "TTL: %d" (max 0 ttl);
               ("Urgency: " ^ match urgency with Very_low -> "very-low" | Low -> "low" | Normal -> "normal" | High -> "high");
               "Content-Encoding: aes128gcm";
               "Content-Type: application/octet-stream";
               "Authorization: "
               ^ Vapid.authorization vapid ~audience:(Subscription.audience subscription) ~subject
                   ~expires:(Unix.gettimeofday () +. 43_200.);
             ]
           ~body ~redirects:Integration.Http.Stay Api.Post (Subscription.endpoint subscription))
