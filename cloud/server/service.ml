(** An open [/link] socket and the lock that keeps its frames in order. *)
type socket = { websocket : Dream.websocket; lock : Lwt_mutex.t }

let handler store budget =
  let hub = ref (Hub.empty budget) in
  let sockets : (int, socket) Hashtbl.t = Hashtbl.create 16 in
  let open Lwt.Syntax in
  let reply ?(status = `OK) json = Dream.json ~status (Yojson.Safe.to_string json) in
  let refuse = function
    | `Store (Store.Unavailable report) -> reply ~status:`Internal_Server_Error (`Assoc [ ("code", `String "store_unavailable"); ("report", `String report) ])
    | `Store (Store.Refused problem) | `Problem problem ->
        let status =
          match (problem : Cloud_wire.Problem.t) with
          | Unauthenticated | Challenge_unknown | Signature_invalid -> `Unauthorized
          | One_account_only | Device_revoked -> `Forbidden
          | Device_unknown | Peer_offline _ -> `Not_Found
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
  let perform actions =
    Lwt.join
      (List.map
         (fun action ->
           let deliver link run =
             Option.fold ~none:Lwt.return_unit
               ~some:(fun socket -> Lwt_mutex.with_lock socket.lock (fun () -> Lwt.catch (fun () -> run socket.websocket) (fun _ -> Lwt.return_unit)))
               (Hashtbl.find_opt sockets link)
           in
           match action with
           | Hub.Send { link; message } ->
               deliver (link :> int) (fun websocket -> Dream.send websocket (Yojson.Safe.to_string (Cloud_wire.Link.Down.to_json message)))
           | Drop link -> deliver (link :> int) (fun websocket -> Dream.close_websocket websocket))
         actions)
  in
  let step transition =
    let next, actions = transition !hub in
    hub := next;
    perform actions
  in
  let link (member : Member.t) =
    Dream.websocket (fun websocket ->
        let next, joined, actions = Hub.join !hub member in
        let named = Cloud_wire.Name.to_string member.device.name in
        hub := next;
        Hashtbl.replace sockets (joined :> int) { websocket; lock = Lwt_mutex.create () };
        Dream.log "link: %s (%s) joined" named (Cloud_wire.Device.Id.to_string member.device.id);
        let* () = perform actions in
        let rec listen () =
          let* heard = Dream.receive websocket in
          match heard with
          | None ->
              Hashtbl.remove sockets (joined :> int);
              Dream.log "link: %s left" named;
              step (fun hub -> Hub.leave hub joined)
          | Some text ->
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
                        | Serve { origin; candidates } ->
                            Dream.log "link: %s serves its core (%s, %d direct candidates)" named (Cloud_wire.Origin.to_string origin) (List.length candidates)
                        | Frame _ -> ());
                        step (fun hub -> Hub.hear hub ~now:(Unix.gettimeofday ()) joined message))
                      messages
              in
              let* () = perform [ Hub.Send { link = joined; message = Taken } ] in
              listen ()
        in
        listen ())
  in
  Dream.router
    [
      Dream.get "/" (fun _ ->
          Dream.html
            "<!doctype html><title>TeaIDE cloud v0</title><p>TeaIDE cloud v0. <strong>Pseudo sign-in for local testing</strong>: one account, signed in by name alone, with no proof.</p>");
      Dream.post "/signin" (fun request ->
          let* asked = body request Cloud_wire.Sign_in.of_json in
          answered Cloud_wire.Sign_in.answer_to_json
            (Result.bind asked (fun (asked : Cloud_wire.Sign_in.t) -> Store.sign_in store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets (Dev asked.name))));
      Dream.post "/devices" (fun request ->
          let* asked = body request Cloud_wire.Enrol.of_json in
          answered Cloud_wire.Device.to_json
            (Result.bind (principal request) (function
              | Store.Owner account -> Result.bind asked (Store.enrol store ~now:(Unix.gettimeofday ()) ~random:Cloud_seal.Entropy.octets account)
              | Member _ -> Error (`Problem Cloud_wire.Problem.Unauthenticated))));
      Dream.get "/devices" (fun request ->
          answered
            (fun devices -> `Assoc [ ("devices", `List (List.map Cloud_wire.Device.to_json devices)) ])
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
              let* () = step (fun hub -> Hub.revoked hub device) in
              reply (`Assoc [ ("revoked", Cloud_wire.Device.Id.to_json device) ]));
      Dream.post "/challenge" (fun request ->
          let* asked = body request Cloud_wire.Challenge.request_of_json in
          answered
            (fun challenge -> `Assoc [ ("challenge", Cloud_wire.Challenge.to_json challenge) ])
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
