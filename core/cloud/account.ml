open Lwt.Syntax

type standing = Unconfigured | Signed_out of Cloud_wire.Origin.t | Signed_in of Credentials.t
type error = No_server | Not_signed_in | Not_signing_in | Unknown_device of string
type ended = Expired | Failed of string
type attempt = Idle | Pending of { way : Cloud_wire.Pending.way; started : Cloud_wire.Pending.started; until : float } | Ended of ended

(** Whether this core is served over the cloud: not yet known, known with no link up, or linked. *)
type serving = Unserved | Served of { core : Cloud_wire.Origin.t; phones : Phone.t; doors : unit -> Cloud_wire.Door.t list; say : string -> unit; link : Link.t option }

type t = {
  config : string;
  server : Cloud_wire.Origin.t option;
  device : Cloud_wire.Name.t;
  browse : string -> unit Lwt.t;
  every : float;
  changed : unit -> unit;
  mutable listed : Cloud_wire.Device.t list;
  mutable company : Cloud_wire.Company.standing option;  (** As last read; none before that, signed out, or on a cloud without companies. *)
  mutable serving : serving;
  mutable offered : Cloud_wire.Pending.offer option;
  mutable attempt : attempt;
  mutable round : int;
  signing : Lwt_mutex.t;
}

let create ~config ~server ~device ~browse ~every ~changed =
  { config; server; device; browse; every; changed; listed = []; company = Kept_company.read ~config; serving = Unserved; offered = None; attempt = Idle; round = 0; signing = Lwt_mutex.create () }

let standing t =
  match Credentials.read ~config:t.config with
  | Ok (Signed_in credentials) -> Signed_in credentials
  | Ok Signed_out | Error (`Credentials _) -> Option.fold ~none:Unconfigured ~some:(fun server -> Signed_out server) t.server

let devices t = t.listed
let company t = t.company

let placed t company =
  let known = t.company in
  t.company <- company;
  match known = company with
  | true -> ()
  | false ->
      Kept_company.write ~config:t.config company;
      t.changed ()

let kept t listed =
  let same =
    List.equal (fun (a : Cloud_wire.Device.t) (b : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.equal a.id b.id && Cloud_wire.Name.equal a.name b.name && a.kind = b.kind) t.listed listed
  in
  t.listed <- listed;
  match same with true -> () | false -> t.changed ()

let unlinked t =
  match t.serving with
  | Served { core; phones; doors; say; link = Some link } ->
      t.serving <- Served { core; phones; doors; say; link = None };
      Lwt.map (fun () -> say "cloud: unlinked") (Link.stop link)
  | Served { link = None; _ } | Unserved -> Lwt.return_unit

let asked t server =
  let+ offered = Client.offer server in
  Result.iter
    (fun offered ->
      let known = t.offered in
      t.offered <- Some offered;
      match known = Some offered with true -> () | false -> t.changed ())
    offered

let forgotten t =
  let forgotten = Credentials.forget ~config:t.config in
  t.listed <- [];
  t.company <- None;
  Kept_company.write ~config:t.config None;
  t.changed ();
  (match standing t with Signed_out server -> Lwt.async (fun () -> asked t server) | Unconfigured | Signed_in _ -> ());
  forgotten

let linked t =
  match (t.serving, standing t) with
  | Served { core; phones; doors; say; link = None }, Signed_in credentials ->
      let link = Link.start credentials (Serving { core; phones; doors }) ~say in
      t.serving <- Served { core; phones; doors; say; link = Some link };
      Lwt.async (fun () ->
          let* () = Link.revoked link in
          match standing t with
          | Signed_in { device; _ } when Cloud_wire.Device.Id.equal device.id credentials.device.id ->
              let+ () = unlinked t in
              Result.iter_error (fun (`Credentials failure) -> say ("cloud: " ^ Yojson.Safe.to_string (Credentials.json_of_error failure))) (forgotten t)
          | Signed_in _ | Unconfigured | Signed_out _ -> Lwt.return_unit)
  | Served { link = Some _; _ }, _ | Served _, (Unconfigured | Signed_out _) | Unserved, _ -> ()

let serve t ~core ~phones ~doors ~say =
  t.serving <- Served { core; phones; doors; say; link = None };
  linked t

let announce t = match t.serving with Served { link = Some link; _ } -> Link.announce link | Served { link = None; _ } | Unserved -> Lwt.return_unit

let here t =
  linked t;
  match (t.serving, standing t) with
  | Served { link = Some _; _ }, Signed_in credentials -> Some credentials.device
  | Served _, (Signed_in _ | Unconfigured | Signed_out _) | Unserved, _ -> None

let read t (credentials : Credentials.t) =
  let+ listed = Client.devices credentials.server credentials.session
  and+ company = Client.company credentials.server credentials.session in
  Result.iter (kept t) listed;
  Result.iter (fun company -> placed t (Some company)) company

let sign_in t name =
  Lwt_mutex.with_lock t.signing (fun () ->
      match standing t with
      | Unconfigured -> Lwt.return_error (`Account No_server)
      | Signed_out server | Signed_in { server; _ } ->
          let* signed = Client.login ~config:t.config ~server ~name ~device:t.device in
          let* () = Result.fold ~ok:(fun (login : Client.login) -> read t login.credentials) ~error:(fun _ -> Lwt.return_unit) signed in
          let* () = unlinked t in
          linked t;
          t.changed ();
          Lwt.return signed)

let offer t = t.offered
let attempt t = t.attempt

let begin_ t way =
  match standing t with
  | Unconfigured -> Lwt.return_error (`Account No_server)
  | Signed_out server | Signed_in { server; _ } ->
      let+ started = Client.start server way in
      Result.map
        (fun (started : Cloud_wire.Pending.started) ->
          t.round <- t.round + 1;
          let mine = t.round and until = Unix.gettimeofday () +. float_of_int started.left in
          t.attempt <- Pending { way; started; until };
          t.changed ();
          let ended why =
            t.attempt <- Ended why;
            t.changed ();
            Lwt.return_unit
          in
          let rec follow () =
            let* () = Lwt_unix.sleep t.every in
            match (t.round = mine, t.attempt) with
            | false, _ | true, (Idle | Ended _) -> Lwt.return_unit
            | true, Pending _ when Unix.gettimeofday () > until -> ended Expired
            | true, Pending _ -> (
                let* polled = Client.poll server started.poll in
                match (t.round = mine, polled) with
                | false, _ -> Lwt.return_unit
                | true, Ok Waiting -> follow ()
                | true, Ok (Signed answer) -> (
                    let* enrolled =
                      Lwt_mutex.with_lock t.signing (fun () ->
                          let* signed = Client.enrol ~config:t.config ~server answer ~device:t.device in
                          let* () = Result.fold ~ok:(fun (login : Client.login) -> read t login.credentials) ~error:(fun _ -> Lwt.return_unit) signed in
                          let* () = unlinked t in
                          linked t;
                          Lwt.return signed)
                    in
                    match enrolled with
                    | Ok _ ->
                        t.attempt <- Idle;
                        t.changed ();
                        Lwt.return_unit
                    | Error (`Client failure) -> ended (Failed (Yojson.Safe.to_string (Client.json_of_error failure)))
                    | Error (`Credentials failure) -> ended (Failed (Yojson.Safe.to_string (Credentials.json_of_error failure))))
                | true, Error (`Client (Client.Refused Cloud_wire.Problem.Sign_in_expired)) -> ended Expired
                | true, Error (`Client (Client.Refused (Cloud_wire.Problem.Sign_in_failed report))) -> ended (Failed report)
                | true, Error (`Client (Client.Refused Cloud_wire.Problem.Sign_in_unknown)) -> ended (Failed "the TeaIDE cloud no longer knows this sign-in")
                | true, Error (`Client (Client.Refused _ | Unreachable _ | Garbled _)) -> follow ())
          in
          Lwt.async (fun () -> Lwt.catch (fun () -> t.browse started.page) (fun _ -> Lwt.return_unit));
          Lwt.async follow;
          started)
        started

let stop t =
  match (t.attempt, standing t) with
  | Pending { started; _ }, (Signed_out server | Signed_in { server; _ }) ->
      t.round <- t.round + 1;
      t.attempt <- Idle;
      t.changed ();
      Lwt.async (fun () -> Lwt.map ignore (Client.cancel server started.poll));
      Ok ()
  | Pending _, Unconfigured | (Idle | Ended _), _ -> Error (`Account Not_signing_in)

let reopen t =
  match t.attempt with
  | Pending { started; _ } -> Lwt.map Result.ok (t.browse started.page)
  | Idle | Ended _ -> Lwt.return_error (`Account Not_signing_in)

let sign_out t =
  match standing t with
  | Unconfigured | Signed_out _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in credentials ->
      let* () = unlinked t in
      let* _ = Client.revoke credentials.server credentials.session credentials.device.id in
      Lwt.return (forgotten t)

let revoke t device =
  match (standing t, Cloud_wire.Device.Id.of_string device) with
  | (Unconfigured | Signed_out _), _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in _, None -> Lwt.return_error (`Account (Unknown_device device))
  | Signed_in credentials, Some id when Cloud_wire.Device.Id.equal id credentials.device.id -> sign_out t
  | Signed_in credentials, Some id ->
      let* revoked = Client.revoke credentials.server credentials.session id in
      let* () = read t credentials in
      Lwt.return (Result.map (fun _ -> ()) revoked)

let run_company t act =
  match standing t with
  | Unconfigured | Signed_out _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in credentials ->
      let+ company = Client.run_company credentials.server credentials.session act in
      Result.map (fun company -> placed t (Some company)) company

let passed t pass =
  match standing t with
  | Unconfigured | Signed_out _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in credentials -> Client.pass credentials.server credentials.session pass

let rec watch t ~every =
  let* () =
    match standing t with
    | Signed_in credentials ->
        linked t;
        read t credentials
    | Unconfigured -> unlinked t
    | Signed_out server ->
        let* () = unlinked t in
        asked t server
  in
  let* () = Lwt_unix.sleep every in
  watch t ~every
