module Db = Cloud_sql.Make (Sqlgg_sqlite3)

type t = Sqlite3.db
type error = Refused of Cloud_wire.Problem.t | Unavailable of string
type principal = Owner of Cloud_wire.Account.t | Member of Member.t

let account_session_lifetime = 30. *. 86400.
let device_session_lifetime = 86400.
let challenge_lifetime = 120.
let digest secret = Digestif.SHA256.to_hex (Digestif.SHA256.digest_string secret)
let refused problem = Error (`Store (Refused problem))
let corrupt what = Error (`Store (Unavailable ("a stored " ^ what ^ " does not read back")))

let guarded operation run =
  Observe.stored operation (fun span ->
      let result =
        match run () with
        | result -> result
        | exception (Sqlgg_sqlite3.Oops report | Sqlite3.Error report | Sqlite3.SqliteError report | Sqlite3.InternalError report) ->
            Error (`Store (Unavailable report))
      in
      ignore (Telemetry.Span.outcome span Fun.id (match result with Error (`Store (Unavailable _)) -> Error "store_unavailable" | Ok _ | Error _ -> Ok ()));
      result)

let account_of_row (id, name) =
  match (Cloud_wire.Account.Id.of_string id, Cloud_wire.Name.of_string name) with
  | Some id, Some name -> Ok { Cloud_wire.Account.id; name }
  | _ -> corrupt "account"

let device_of_row ~id ~name ~sign_key ~box_key ~kind =
  let decode text = Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet text) in
  match
    ( Cloud_wire.Device.Id.of_string id,
      Cloud_wire.Name.of_string name,
      Option.bind (decode sign_key) Cloud_wire.Public_key.Sign.of_octets,
      Option.bind (decode box_key) Cloud_wire.Public_key.Box.of_octets,
      Option.fold ~none:(Some None) ~some:(fun text -> Option.map Option.some (Cloud_wire.Kind.of_string text)) kind )
  with
  | Some id, Some name, Some sign, Some box, Some kind -> Ok { Cloud_wire.Device.id; name; sign; box; kind }
  | _ -> corrupt "device"

let open_ path =
  match Sqlite3.db_open path with
  | exception Sqlite3.Error report -> Error (`Store (Unavailable report))
  | db ->
      Sqlite3.busy_timeout db 2000;
      guarded "open" (fun () ->
          List.iter
            (fun create -> ignore (create db))
            [ Db.create_account; Db.create_accounts; Db.create_identities; Db.create_account_sessions; Db.create_devices; Db.create_challenges; Db.create_device_sessions ];
          ignore (Db.carry_v0_account db);
          (match Db.add_device_kind db with
          | _ -> ()
          | exception (Sqlgg_sqlite3.Oops _ | Sqlite3.Error _ | Sqlite3.SqliteError _) -> ignore (Db.device_kinds_readable db));
          Ok db)

let close db = ignore (Sqlite3.db_close db)

let sign_in db ~now ~random identity ~name =
  guarded "sign_in" (fun () ->
      let provider = Cloud_wire.Identity.provider identity and subject = Cloud_wire.Identity.subject identity in
      let found =
        match Db.account_of_identity db ~provider ~subject with
        | Some row -> account_of_row row
        | None ->
            let account = { Cloud_wire.Account.id = Cloud_wire.Account.Id.fresh random; name } in
            let id = Cloud_wire.Account.Id.to_string account.id in
            ignore (Db.add_account db ~id ~name:(Cloud_wire.Name.to_string name) ~created:now);
            ignore (Db.add_identity db ~provider ~subject ~account:id);
            Ok account
      in
      Result.map
        (fun (account : Cloud_wire.Account.t) ->
          let session = Cloud_wire.Session.fresh_account random in
          ignore
            (Db.add_account_session db
               ~digest:(digest (Cloud_wire.Session.secret session))
               ~account:(Cloud_wire.Account.Id.to_string account.id)
               ~expires:(now +. account_session_lifetime));
          { Cloud_wire.Sign_in.account; session; via = Cloud_wire.Identity.via identity })
        found)

let principal db ~now bearer =
  guarded "principal" (fun () ->
      match bearer with
      | Cloud_wire.Session.Account session ->
          Option.fold ~none:(refused Cloud_wire.Problem.Unauthenticated)
            ~some:(fun row -> Result.map (fun account -> Owner account) (account_of_row row))
            (Db.account_of_session db ~digest:(digest (Cloud_wire.Session.secret session)) ~now)
      | Device session ->
          Option.fold ~none:(refused Cloud_wire.Problem.Unauthenticated)
            ~some:(fun (id, account, name, sign_key, box_key, kind) ->
              match Cloud_wire.Account.Id.of_string account with
              | None -> corrupt "device"
              | Some account -> Result.map (fun device -> Member { Member.account; device }) (device_of_row ~id ~name ~sign_key ~box_key ~kind))
            (Db.device_of_session db ~digest:(digest (Cloud_wire.Session.secret session)) ~now))

let enrol db ~now ~random (account : Cloud_wire.Account.t) (asked : Cloud_wire.Enrol.t) =
  guarded "enrol" (fun () ->
      let owner = Cloud_wire.Account.Id.to_string account.id in
      let encode octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets in
      let sign_key = encode (Cloud_wire.Public_key.Sign.to_octets asked.sign) in
      match (Db.live_device_keyed db ~account:owner ~sign_key, Db.live_device_named db ~account:owner ~name:(Cloud_wire.Name.to_string asked.name)) with
      | Some (id, name, sign_key, box_key, None), _ ->
          Option.iter (fun kind -> ignore (Db.record_device_kind db ~kind:(Some (Cloud_wire.Kind.to_string kind)) ~id)) asked.kind;
          device_of_row ~id ~name ~sign_key ~box_key ~kind:(Option.map Cloud_wire.Kind.to_string asked.kind)
      | Some (id, name, sign_key, box_key, (Some _ as kind)), _ -> device_of_row ~id ~name ~sign_key ~box_key ~kind
      | None, Some _ -> refused (Cloud_wire.Problem.Device_name_taken asked.name)
      | None, None ->
          let device = { Cloud_wire.Device.id = Cloud_wire.Device.Id.fresh random; name = asked.name; sign = asked.sign; box = asked.box; kind = asked.kind } in
          ignore
            (Db.add_device db ~id:(Cloud_wire.Device.Id.to_string device.id) ~account:owner ~name:(Cloud_wire.Name.to_string device.name) ~sign_key
               ~box_key:(encode (Cloud_wire.Public_key.Box.to_octets device.box))
               ~enrolled:now
               ~kind:(Option.map Cloud_wire.Kind.to_string device.kind));
          Ok device)

let devices db account =
  guarded "devices" (fun () ->
      List.fold_right
        (fun row rest -> Result.bind rest (fun rest -> Result.map (fun device -> device :: rest) row))
        (Db.List.live_devices db ~account:(Cloud_wire.Account.Id.to_string account) device_of_row)
        (Ok []))

let revoke db ~now account device =
  guarded "revoke" (fun () ->
      let id = Cloud_wire.Device.Id.to_string device in
      match Int64.to_int (Db.revoke_device db ~revoked:(Some now) ~id ~account:(Cloud_wire.Account.Id.to_string account)).affected_rows with
      | 0 -> refused Cloud_wire.Problem.Device_unknown
      | _ ->
          ignore (Db.forget_device_sessions db ~device:id);
          ignore (Db.forget_device_challenges db ~device:id);
          Ok device)

let live db device =
  match Db.device_standing db ~id:(Cloud_wire.Device.Id.to_string device) with
  | None -> refused Cloud_wire.Problem.Device_unknown
  | Some (_, _, _, _, _, Some _) -> refused Cloud_wire.Problem.Device_revoked
  | Some (_, name, sign_key, box_key, kind, None) -> device_of_row ~id:(Cloud_wire.Device.Id.to_string device) ~name ~sign_key ~box_key ~kind

let challenge db ~now ~random device =
  guarded "challenge" (fun () ->
      Result.map
        (fun (_ : Cloud_wire.Device.t) ->
          ignore (Db.forget_expired db ~now);
          let challenge = Cloud_wire.Challenge.fresh random in
          ignore
            (Db.add_challenge db
               ~digest:(digest (Cloud_wire.Challenge.octets challenge))
               ~device:(Cloud_wire.Device.Id.to_string device)
               ~expires:(now +. challenge_lifetime));
          challenge)
        (live db device))

let prove db ~now ~random (proof : Cloud_wire.Proof.t) =
  guarded "prove" (fun () ->
      Result.bind (live db proof.device) (fun (device : Cloud_wire.Device.t) ->
          let taken =
            Db.take_challenge db ~digest:(digest (Cloud_wire.Challenge.octets proof.challenge)) ~device:(Cloud_wire.Device.Id.to_string device.id) ~now
          in
          match
            ( Int64.to_int taken.affected_rows,
              Cloud_seal.Keys.verified device.sign ~signature:proof.signature (Cloud_wire.Challenge.statement ~device:device.id proof.challenge) )
          with
          | 0, _ -> refused Cloud_wire.Problem.Challenge_unknown
          | _, None -> refused Cloud_wire.Problem.Signature_invalid
          | _, Some _ ->
              let session = Cloud_wire.Session.fresh_device random in
              let expires = now +. device_session_lifetime in
              ignore
                (Db.add_device_session db ~digest:(digest (Cloud_wire.Session.secret session)) ~device:(Cloud_wire.Device.Id.to_string device.id) ~expires);
              Ok { Cloud_wire.Proof.session; expires }))
