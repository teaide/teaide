open Lwt.Syntax

type standing = Unconfigured | Signed_out of Cloud_wire.Origin.t | Signed_in of Credentials.t
type error = No_server | Not_signed_in | Unknown_device of string

(** Whether this core is served over the cloud: not yet known, known with no link up, or linked. *)
type serving = Unserved | Served of { core : Cloud_wire.Origin.t; say : string -> unit; link : Link.t option }

type t = {
  config : string;
  server : Cloud_wire.Origin.t option;
  device : Cloud_wire.Name.t;
  changed : unit -> unit;
  mutable listed : Cloud_wire.Device.t list;
  mutable serving : serving;
  signing : Lwt_mutex.t;
}

let create ~config ~server ~device ~changed = { config; server; device; changed; listed = []; serving = Unserved; signing = Lwt_mutex.create () }

let standing t =
  match Credentials.read ~config:t.config with
  | Ok (Signed_in credentials) -> Signed_in credentials
  | Ok Signed_out | Error (`Credentials _) -> Option.fold ~none:Unconfigured ~some:(fun server -> Signed_out server) t.server

let devices t = t.listed

let kept t listed =
  let same =
    List.equal (fun (a : Cloud_wire.Device.t) (b : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.equal a.id b.id && Cloud_wire.Name.equal a.name b.name && a.kind = b.kind) t.listed listed
  in
  t.listed <- listed;
  match same with true -> () | false -> t.changed ()

let linked t =
  match (t.serving, standing t) with
  | Served { core; say; link = None }, Signed_in credentials -> t.serving <- Served { core; say; link = Some (Link.start credentials (Serving { core }) ~say) }
  | Served { link = Some _; _ }, _ | Served _, (Unconfigured | Signed_out _) | Unserved, _ -> ()

let unlinked t =
  match t.serving with
  | Served { core; say; link = Some link } ->
      t.serving <- Served { core; say; link = None };
      Lwt.map (fun () -> say "cloud: unlinked") (Link.stop link)
  | Served { link = None; _ } | Unserved -> Lwt.return_unit

let serve t ~core ~say =
  t.serving <- Served { core; say; link = None };
  linked t

let read t (credentials : Credentials.t) =
  let+ listed = Client.devices credentials.server credentials.session in
  Result.iter (kept t) listed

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

let sign_out t =
  match standing t with
  | Unconfigured | Signed_out _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in credentials ->
      let* () = unlinked t in
      let* _ = Client.revoke credentials.server credentials.session credentials.device.id in
      let forgotten = Credentials.forget ~config:t.config in
      t.listed <- [];
      t.changed ();
      Lwt.return forgotten

let revoke t device =
  match (standing t, Cloud_wire.Device.Id.of_string device) with
  | (Unconfigured | Signed_out _), _ -> Lwt.return_error (`Account Not_signed_in)
  | Signed_in _, None -> Lwt.return_error (`Account (Unknown_device device))
  | Signed_in credentials, Some id when Cloud_wire.Device.Id.equal id credentials.device.id -> sign_out t
  | Signed_in credentials, Some id ->
      let* revoked = Client.revoke credentials.server credentials.session id in
      let* () = read t credentials in
      Lwt.return (Result.map (fun _ -> ()) revoked)

let rec watch t ~every =
  let* () = match standing t with Signed_in credentials -> read t credentials | Unconfigured | Signed_out _ -> Lwt.return_unit in
  let* () = Lwt_unix.sleep every in
  watch t ~every
