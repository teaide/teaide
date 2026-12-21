open Lwt.Syntax

type role = Dialing | Serving of { core : Cloud_wire.Origin.t; phones : Phone.t; doors : unit -> Cloud_wire.Door.t list }
type error = Offline

(** A relayed stream's frames as they arrive. *)
type inbox = { push : string option -> unit; frames : string Lwt_stream.t }

(** Whether the link keeps itself up, or was stopped for good. *)
type running = Running | Stopped

type t = {
  credentials : Credentials.t;
  mutable socket : Socket.t option;
  mutable connection : int;  (** Counts the connections, so a writer knows its own has ended. *)
  mutable peers : Cloud_wire.Peer.t list;
  mutable heard : Cloud_wire.Peer.t list Lwt.t * Cloud_wire.Peer.t list Lwt.u;
  mutable directory : (float * Cloud_wire.Device.t list) option;
  outbox : Outbox.t;
  mutable taken : unit Lwt.u option;  (** Who waits for the server to take the batch in flight. *)
  queued : unit Lwt_condition.t;
  room : unit Lwt_condition.t;
  inboxes : (string, inbox) Hashtbl.t;
  mutable running : running;
  gone : unit Lwt.t * unit Lwt.u;  (** Told once the cloud no longer has this device on the account. *)
  mutable listeners : Lwt_unix.file_descr list;  (** The direct candidates' sockets, closed when it stops. *)
  mutable served : unit -> unit Lwt.t;  (** Says this core again, with its doors as they are now. *)
}

let peers t = t.peers
let presence t = fst t.heard
let revoked t = fst t.gone

let rec up t message =
  match Option.map (fun _ -> Outbox.push t.outbox message) t.socket with
  | None -> Lwt.return_unit
  | Some Full ->
      let* () = Lwt_condition.wait t.room in
      up t message
  | Some Queued ->
      Lwt_condition.signal t.queued ();
      Lwt.return_unit

let inbox t stream =
  let frames, push = Lwt_stream.create () in
  let inbox = { push; frames } in
  Hashtbl.replace t.inboxes (Cloud_wire.Stream.Id.to_string stream) inbox;
  inbox

let relayed t stream inbox =
  {
    Tunnel.send = (fun data -> up t (Frame { stream; data }));
    receive = (fun () -> Lwt_stream.get inbox.frames);
    close =
      (fun () ->
        Hashtbl.remove t.inboxes (Cloud_wire.Stream.Id.to_string stream);
        up t (Close { stream }));
  }

let stream t peer =
  match t.socket with
  | None -> Error (`Link Offline)
  | Some _ ->
      let stream = Cloud_wire.Stream.Id.fresh Cloud_seal.Entropy.octets in
      let inbox = inbox t stream in
      Lwt.async (fun () -> up t (Open { stream; peer }));
      Ok (relayed t stream inbox)

let known t device =
  let fresh = Option.bind t.directory (fun (at, devices) -> match Unix.gettimeofday () -. at < 10. with true -> Some devices | false -> None) in
  let+ devices =
    Option.fold
      ~none:(fun () ->
        let+ listed = Client.devices t.credentials.server t.credentials.session in
        Result.fold
          ~ok:(fun devices ->
            t.directory <- Some (Unix.gettimeofday (), devices);
            devices)
          ~error:(fun (`Client _) -> [])
          listed)
      ~some:(fun devices () -> Lwt.return devices)
      fresh ()
  in
  List.find_opt (fun (found : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.equal found.id device) devices

let start credentials role ~say =
  let t =
    {
      credentials;
      socket = None;
      connection = 0;
      peers = [];
      heard = Lwt.wait ();
      directory = None;
      outbox = Outbox.create ();
      taken = None;
      queued = Lwt_condition.create ();
      room = Lwt_condition.create ();
      inboxes = Hashtbl.create 8;
      running = Running;
      gone = Lwt.wait ();
      listeners = [];
      served = (fun () -> Lwt.return_unit);
    }
  in
  let rec write socket connection =
    let batch messages =
      let taken, told = Lwt.wait () in
      t.taken <- Some told;
      let* () = Socket.send socket (Yojson.Safe.to_string (Cloud_wire.Link.Up.batch_to_json messages)) in
      let* answered = Lwt.pick [ Lwt.map (fun () -> `Taken) taken; Lwt.map (fun () -> `Silent) (Lwt_unix.sleep 30.) ] in
      match answered with `Taken -> write socket connection | `Silent -> Socket.close socket
    in
    match t.connection = connection with
    | false -> Lwt.return_unit
    | true -> (
        match Outbox.take t.outbox ~bytes:1_048_576 with
        | [] -> (
            let* woken = Lwt.pick [ Lwt.map (fun () -> `Queued) (Lwt_condition.wait t.queued); Lwt.map (fun () -> `Quiet) (Lwt_unix.sleep 20.) ] in
            match (woken, t.connection = connection) with `Queued, _ | `Quiet, false -> write socket connection | `Quiet, true -> batch [])
        | messages ->
            Lwt_condition.broadcast t.room ();
            batch messages)
  in
  let serve core ~path ~known (carrier : Tunnel.carrier) =
    let* answered = Tunnel.answer credentials ~known carrier in
    match answered with
    | Error (`Tunnel failure) ->
        say ("cloud: refused a connection: " ^ Tunnel.describe failure);
        carrier.close ()
    | Ok ({ kind = Some Phone; _ }, _) -> carrier.close ()
    | Ok ((peer : Cloud_wire.Device.t), channel) -> (
        match (core : Cloud_wire.Origin.t) with
        | Secure _ -> carrier.close ()
        | Plain { host; port } -> (
            let* connected = Line.tcp ~host ~port in
            match connected with
            | Error (`Line _) -> carrier.close ()
            | Ok socket ->
                say (Printf.sprintf "cloud: %s opened this core (%s)" (Cloud_wire.Name.to_string peer.name) path);
                Tunnel.pump channel carrier socket))
  in
  let listen core reach host =
    let listener = Lwt_unix.socket (Unix.domain_of_sockaddr (Unix.ADDR_INET (host, 0))) Unix.SOCK_STREAM 0 in
    Lwt_unix.setsockopt listener Unix.SO_REUSEADDR true;
    Lwt.catch
      (fun () ->
        let* () = Lwt_unix.bind listener (Unix.ADDR_INET (host, 0)) in
        Lwt_unix.listen listener 64;
        t.listeners <- listener :: t.listeners;
        let rec accept () =
          let* client, _ = Lwt_unix.accept listener in
          Lwt.async (fun () -> Lwt.catch (fun () -> serve core ~path:"direct" ~known:(known t) (Tunnel.direct client)) (fun _ -> Lwt.return_unit));
          accept ()
        in
        Lwt.async (fun () -> Lwt.catch accept (fun _ -> Lwt.return_unit));
        Lwt.return
          (match Lwt_unix.getsockname listener with
          | Unix.ADDR_INET (_, port) -> Option.to_list (Cloud_wire.Candidate.make reach ~host ~port)
          | Unix.ADDR_UNIX _ -> []))
      (fun _ -> Lwt.return [])
  in
  let hear core text =
    match Result.bind (try Ok (Yojson.Safe.from_string text) with Yojson.Json_error _ -> Error (`Cloud_wire { Cloud_wire.Decode.at = "message"; expected = "JSON" })) Cloud_wire.Link.Down.of_json with
    | Error (`Cloud_wire (error : Cloud_wire.Decode.error)) -> say ("cloud: an unreadable link message: " ^ error.at ^ ": " ^ error.expected)
    | Ok (Presence peers) ->
        t.peers <- peers;
        let _, told = t.heard in
        t.heard <- Lwt.wait ();
        Lwt.wakeup_later told peers
    | Ok (Visited { stream; door }) ->
        Option.iter
          (fun (_, phones, _) ->
            let carrier = relayed t stream (inbox t stream) in
            Lwt.async (fun () -> Lwt.catch (fun () -> Phone.visit credentials phones ~door carrier) (fun _ -> Lwt.return_unit)))
          core
    | Ok (Opened { stream; peer }) ->
        Option.iter
          (fun (core, phones, _) ->
            let carrier = relayed t stream (inbox t stream) in
            Lwt.async (fun () ->
                Lwt.catch
                  (fun () ->
                    let* found = known t peer in
                    match found with
                    | Some ({ kind = Some Phone; _ } as phone) -> Phone.answer credentials phones ~peer:phone carrier
                    | Some { kind = Some Computer | None; _ } | None ->
                        serve core ~path:"relay" carrier ~known:(fun device ->
                            match Cloud_wire.Device.Id.equal device peer with true -> known t device | false -> Lwt.return_none))
                  (fun _ -> Lwt.return_unit)))
          core
    | Ok (Frame { stream; data }) -> Option.iter (fun inbox -> inbox.push (Some data)) (Hashtbl.find_opt t.inboxes (Cloud_wire.Stream.Id.to_string stream))
    | Ok (Closed { stream }) ->
        Option.iter
          (fun inbox ->
            Hashtbl.remove t.inboxes (Cloud_wire.Stream.Id.to_string stream);
            inbox.push None)
          (Hashtbl.find_opt t.inboxes (Cloud_wire.Stream.Id.to_string stream))
    | Ok (Refused problem) -> say ("cloud: refused: " ^ Yojson.Safe.to_string (Cloud_wire.Problem.to_json problem))
    | Ok Taken ->
        Option.iter (fun told -> Lwt.wakeup_later told ()) t.taken;
        t.taken <- None
  in
  let rec run core candidates attempt =
    let retry () =
      let* () = Lwt_unix.sleep (Float.min 30. (2. ** float_of_int attempt)) in
      run core candidates (attempt + 1)
    in
    match t.running with
    | Stopped -> Lwt.return_unit
    | Running -> (
    let* session = Client.session credentials in
    match session with
    | Error (`Client (Client.Refused (Device_revoked | Device_unknown))) ->
        say "cloud: this device is no longer on the account; sign in again";
        Lwt.wakeup_later (snd t.gone) ();
        Lwt.return_unit
    | Error (`Client failure) ->
        say ("cloud: no session: " ^ Yojson.Safe.to_string (Client.json_of_error failure));
        retry ()
    | Ok answer -> (
        let* connected = Socket.connect credentials.server ~path:"/link" ~authorization:(Cloud_wire.Session.authorization answer.session) in
        match connected with
        | Error (`Socket (Socket.Unreachable report)) ->
            say ("cloud: the link did not open: " ^ report);
            retry ()
        | Error (`Socket (Socket.Refused { status; body })) ->
            say (Printf.sprintf "cloud: the link was refused (%d): %s" (Status.code status) body);
            retry ()
        | Ok socket when t.running = Stopped -> Socket.close socket
        | Ok socket ->
            t.socket <- Some socket;
            t.connection <- t.connection + 1;
            Lwt.async (fun () -> write socket t.connection);
            say
              (Printf.sprintf "cloud: linked to %s as %s" (Cloud_wire.Origin.to_string credentials.server) (Cloud_wire.Name.to_string credentials.device.name));
            t.served <- (fun () -> Option.fold ~none:Lwt.return_unit ~some:(fun (core, _, doors) -> up t (Serve { origin = core; candidates; doors = doors () })) core);
            let* () = t.served () in
            let rec listen () =
              let* heard = Socket.receive socket in
              Option.fold ~none:Lwt.return_unit
                ~some:(fun text ->
                  hear core text;
                  listen ())
                heard
            in
            let* () = listen () in
            t.socket <- None;
            t.connection <- t.connection + 1;
            Outbox.clear t.outbox;
            Option.iter (fun told -> Lwt.wakeup_later told ()) t.taken;
            t.taken <- None;
            Lwt_condition.broadcast t.queued ();
            Lwt_condition.broadcast t.room ();
            Hashtbl.iter (fun _ inbox -> inbox.push None) t.inboxes;
            Hashtbl.reset t.inboxes;
            match t.running with
            | Stopped -> Lwt.return_unit
            | Running ->
                say "cloud: the link dropped; reconnecting";
                let* () = Lwt_unix.sleep 1. in
                run core candidates 0))
  in
  Lwt.async (fun () ->
      match role with
      | Dialing -> run None [] 0
      | Serving { core; phones; doors } ->
          let* loopback = listen core Loopback Unix.inet_addr_loopback in
          let* lan =
            Option.fold ~none:(Lwt.return [])
              ~some:(fun address -> match Unix.inet_addr_of_string address with host -> listen core Lan host | exception Failure _ -> Lwt.return [])
              (Sys.getenv_opt "TEAIDE_CLOUD_LAN")
          in
          run (Some (core, phones, doors)) (loopback @ lan) 0);
  t

let announce t = t.served ()

let stop t =
  t.running <- Stopped;
  let listeners = t.listeners in
  t.listeners <- [];
  let* () = Lwt_list.iter_p (fun listener -> Lwt.catch (fun () -> Lwt_unix.close listener) (fun _ -> Lwt.return_unit)) listeners in
  Option.fold ~none:Lwt.return_unit ~some:Socket.close t.socket
