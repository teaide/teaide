module Db = Cloud_sql.Make (Sqlgg_sqlite3)

type t = Sqlite3.db
type error = Refused of Cloud_wire.Problem.t | Unavailable of string
type principal = Owner of Cloud_wire.Account.t | Member of Member.t

let account_session_lifetime = 30. *. 86400.
let device_session_lifetime = 86400.
let challenge_lifetime = 120.
let work_lifetime = 86400.
let pass_lifetime = 3600.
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
            [ Db.create_account; Db.create_accounts; Db.create_identities; Db.create_account_sessions; Db.create_devices; Db.create_challenges; Db.create_device_sessions;
              Db.create_account_emails; Db.create_company_setups; Db.create_companies; Db.create_company_admins; Db.create_company_awaited; Db.create_passes ];
          ignore (Db.carry_v0_account db);
          (match Db.add_device_kind db with
          | _ -> ()
          | exception (Sqlgg_sqlite3.Oops _ | Sqlite3.Error _ | Sqlite3.SqliteError _) -> ignore (Db.device_kinds_readable db));
          Ok db)

let close db = ignore (Sqlite3.db_close db)

(** A proven company as it is kept: what people see of it, where it signs in, and its Microsoft tenant. *)
type kept = { company : Cloud_wire.Company.t; provider : Cloud_wire.Provider.t; tenant : string option }

let kept_of_row (id, name, domain, rule, since, provider, tenant) =
  match
    ( Cloud_wire.Company.Id.of_string id,
      Cloud_wire.Name.of_string name,
      Cloud_wire.Domain.of_string domain,
      Cloud_wire.Company.rule_of_string rule,
      Cloud_wire.Provider.of_string provider )
  with
  | Some id, Some name, Some domain, Some rule, Some provider -> Ok { company = { id; name; domain; since; rule }; provider; tenant }
  | _ -> corrupt "company"

let absent row read = Option.fold row ~none:(Ok None) ~some:(fun row -> Result.map Option.some (read row))
let company_at db domain = absent (Db.company_of_domain db ~domain:(Cloud_wire.Domain.to_string domain)) kept_of_row

let mail_of db account =
  absent
    (Db.email_of_account db ~account:(Cloud_wire.Account.Id.to_string account))
    (fun (email, voucher, tenant, seen) ->
      match (Cloud_wire.Email.of_string email, Mail.voucher_of_parts (voucher, tenant)) with
      | Some email, Some voucher -> Ok ({ Mail.email; voucher }, seen)
      | _ -> corrupt "address")

let lowered email = String.lowercase_ascii (Cloud_wire.Email.to_string email)

let sign_in db ~now ~random ?mail identity ~name =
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
          let own = Cloud_wire.Account.Id.to_string account.id in
          Option.iter
            (fun ({ email; voucher } as mail : Mail.t) ->
              let voucher, tenant = Mail.voucher_to_parts voucher and domain = Cloud_wire.Email.domain email in
              ignore (Db.forget_account_email db ~account:own);
              ignore
                (Db.add_account_email db ~account:own ~email:(Cloud_wire.Email.to_string email) ~domain:(Cloud_wire.Domain.to_string domain) ~voucher ~tenant ~seen:now);
              Result.iter
                (Option.iter (fun { company; tenant; _ } ->
                     Option.iter
                       (fun work ->
                         let company = Cloud_wire.Company.Id.to_string company.id and email = lowered (Mail.Work.email work) in
                         match Int64.to_int (Db.forget_company_awaited db ~company ~email).affected_rows with
                         | 0 -> ()
                         | _ -> ignore (Db.add_company_admin db ~company ~account:own ~added:now))
                       (Mail.Work.at domain ~tenant mail)))
                (company_at db domain))
            mail;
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

let provider_at db domain = guarded "company.provider" (fun () -> Result.map (Option.map (fun kept -> kept.provider)) (company_at db domain))

(** A company an account runs, or is a colleague in. *)
type place = Runs of kept | Works_in of kept

let place db account =
  let open Result.Syntax in
  let* run = absent (Db.company_run_by db ~account:(Cloud_wire.Account.Id.to_string account)) kept_of_row in
  match run with
  | Some kept -> Ok (Some (Runs kept))
  | None ->
      let* mail = mail_of db account in
      Option.fold mail ~none:(Ok None) ~some:(fun ((mail : Mail.t), _) ->
          let domain = Cloud_wire.Email.domain mail.email in
          let* kept = company_at db domain in
          Ok (Option.bind kept (fun kept -> Option.map (fun _ -> Works_in kept) (Mail.Work.at domain ~tenant:kept.tenant mail))))

let standing db account =
  let open Result.Syntax in
  let own = Cloud_wire.Account.Id.to_string account in
  let* place = place db account in
  match place with
  | Some (Works_in { company; _ }) -> Ok (Cloud_wire.Company.Inside { company; seat = Colleague })
  | Some (Runs { company; _ }) ->
      let id = Cloud_wire.Company.Id.to_string company.id in
      let people =
        List.filter_map Fun.id
          (Db.List.company_admins db ~company:id (fun ~id ~name ->
               Option.map (fun name -> match String.equal id own with true -> Cloud_wire.Company.You name | false -> Person name) (Cloud_wire.Name.of_string name)))
      in
      let awaited = List.filter_map (Option.map (fun email -> Cloud_wire.Company.Awaited email)) (Db.List.company_awaited db ~company:id (fun ~email -> Cloud_wire.Email.of_string email)) in
      Ok (Inside { company; seat = Admin (people @ awaited) })
  | None ->
      Option.fold (Db.company_setup db ~account:own) ~none:(Ok Cloud_wire.Company.Outside) ~some:(fun (name, email, record, looked) ->
          match (Cloud_wire.Name.of_string name, Cloud_wire.Email.of_string email) with
          | Some name, Some email ->
              Ok (Cloud_wire.Company.Proving { name; email; record; looked = Option.fold ~none:Cloud_wire.Company.Not_yet ~some:(fun _ -> Cloud_wire.Company.Missing) looked })
          | _ -> corrupt "company setup")

let company db account = guarded "company" (fun () -> standing db account)

let found db ~random account ({ name; email } : Cloud_wire.Company.founding) =
  guarded "company.found" (fun () ->
      let open Result.Syntax in
      let own = Cloud_wire.Account.Id.to_string account and domain = Cloud_wire.Email.domain email in
      let* place = place db account in
      let* taken = company_at db domain in
      match (place, taken) with
      | Some _, _ -> standing db account
      | None, Some _ -> refused (Cloud_wire.Problem.Domain_taken domain)
      | None, None ->
          let fresh () =
            let symbols = "0123456789abcdefghjkmnpqrstvwxyz" in
            let group at = String.init 4 (fun nth -> symbols.[Char.code at.[nth] land 31]) in
            "teaide-domain=" ^ String.concat "-" (List.init 3 (fun _ -> group (random 4)))
          in
          let kept =
            Option.bind (Db.company_setup db ~account:own) (fun (_, before, record, _) ->
                Option.bind (Cloud_wire.Email.of_string before) (fun before ->
                    match Cloud_wire.Domain.equal domain (Cloud_wire.Email.domain before) with true -> Some record | false -> None))
          in
          let record = Option.value kept ~default:(fresh ()) in
          ignore (Db.forget_company_setup db ~account:own);
          ignore
            (Db.add_company_setup db ~account:own ~name:(Cloud_wire.Name.to_string name) ~email:(Cloud_wire.Email.to_string email) ~domain:(Cloud_wire.Domain.to_string domain) ~record);
          standing db account)

type due = { domain : Cloud_wire.Domain.t; record : string }

let due db ~before account =
  guarded "company.due" (fun () ->
      Ok
        (Option.bind (Db.company_setup db ~account:(Cloud_wire.Account.Id.to_string account)) (fun (_, email, record, looked) ->
             match looked with
             | Some at when at > before -> None
             | Some _ | None -> Option.map (fun email -> { domain = Cloud_wire.Email.domain email; record }) (Cloud_wire.Email.of_string email))))

let looked db ~now ~random account found =
  guarded "company.looked" (fun () ->
      let open Result.Syntax in
      let own = Cloud_wire.Account.Id.to_string account in
      match (Db.company_setup db ~account:own, found) with
      | None, _ -> standing db account
      | Some _, None ->
          ignore (Db.look_company_setup db ~looked:(Some now) ~account:own);
          standing db account
      | Some (name, _, _, _), Some ({ domain; provider; tenant } : Directory.proven) -> (
          let* taken = company_at db domain in
          match taken with
          | Some _ -> refused (Cloud_wire.Problem.Domain_taken domain)
          | None ->
              let id = Cloud_wire.Company.Id.to_string (Cloud_wire.Company.Id.fresh random) in
              ignore
                (Db.add_company db ~id ~name ~domain:(Cloud_wire.Domain.to_string domain)
                   ~rule:(Cloud_wire.Company.rule_to_string Unless_chosen)
                   ~provider:(Cloud_wire.Provider.to_string provider) ~tenant ~since:now);
              ignore (Db.add_company_admin db ~company:id ~account:own ~added:now);
              ignore (Db.forget_company_setup db ~account:own);
              standing db account))

let run_by db account run =
  Result.bind (place db account) (function
    | Some (Runs kept) -> run kept
    | Some (Works_in _) -> refused Cloud_wire.Problem.Not_admin
    | None -> refused Cloud_wire.Problem.No_company)

let rule db account rule =
  guarded "company.rule" (fun () ->
      run_by db account (fun { company; _ } ->
          ignore (Db.set_company_rule db ~rule:(Cloud_wire.Company.rule_to_string rule) ~id:(Cloud_wire.Company.Id.to_string company.id));
          standing db account))

let add_admin db ~now account email =
  guarded "company.admin" (fun () ->
      run_by db account (fun { company; tenant; _ } ->
          let id = Cloud_wire.Company.Id.to_string company.id in
          match Cloud_wire.Domain.equal company.domain (Cloud_wire.Email.domain email) with
          | false -> refused (Cloud_wire.Problem.Outside_company { domain = company.domain; signed = Some email })
          | true ->
              let known =
                List.filter_map Fun.id
                  (Db.List.accounts_at_domain db ~domain:(Cloud_wire.Domain.to_string company.domain) (fun ~account ~email:theirs ~voucher ~tenant:held ->
                       Option.bind (Cloud_wire.Email.of_string theirs) (fun theirs ->
                           Option.bind (Mail.voucher_of_parts (voucher, held)) (fun voucher ->
                               Option.bind (Mail.Work.at company.domain ~tenant { email = theirs; voucher }) (fun work ->
                                   match String.equal (lowered (Mail.Work.email work)) (lowered email) with true -> Some account | false -> None)))))
              in
              (match known with
              | [] -> ignore (Db.add_company_awaited db ~company:id ~email:(lowered email) ~added:now)
              | known -> List.iter (fun account -> ignore (Db.add_company_admin db ~company:id ~account ~added:now)) known);
              standing db account))

let pass db ~now ~random account ({ domain; door; box } : Cloud_wire.Pass.wanted) =
  guarded "pass.give" (fun () ->
      let open Result.Syntax in
      let* kept = company_at db domain in
      let* mail = mail_of db account in
      match (kept, mail) with
      | None, _ -> refused Cloud_wire.Problem.No_company
      | Some _, None -> refused (Cloud_wire.Problem.Outside_company { domain; signed = None })
      | Some { tenant; _ }, Some (mail, seen) -> (
          match (Mail.Work.at domain ~tenant mail, seen +. work_lifetime > now) with
          | None, _ -> refused (Cloud_wire.Problem.Outside_company { domain; signed = Some mail.email })
          | Some _, false -> refused Cloud_wire.Problem.Sign_in_stale
          | Some work, true ->
              let pass = Cloud_wire.Pass.fresh random in
              ignore (Db.forget_expired_passes db ~now);
              ignore
                (Db.add_pass db
                   ~digest:(digest (Cloud_wire.Pass.secret pass))
                   ~domain:(Cloud_wire.Domain.to_string domain) ~door:(Cloud_wire.Door.Id.to_string door)
                   ~box:(Cloud_wire.Decode.base64url (Cloud_wire.Public_key.Box.to_octets box))
                   ~email:(Cloud_wire.Email.to_string (Mail.Work.email work))
                   ~expires:(now +. pass_lifetime));
              Ok pass))

let pass_held db ~now pass =
  guarded "pass.read" (fun () ->
      Option.fold (Db.pass_held db ~digest:(digest (Cloud_wire.Pass.secret pass)) ~now) ~none:(refused Cloud_wire.Problem.Pass_unknown)
        ~some:(fun (domain, door, box, email, expires) ->
          match
            ( Cloud_wire.Domain.of_string domain,
              Cloud_wire.Door.Id.of_string door,
              Option.bind (Result.to_option (Cloud_wire.Decode.of_base64url box)) Cloud_wire.Public_key.Box.of_octets,
              Cloud_wire.Email.of_string email )
          with
          | Some domain, Some door, Some box, Some email -> Ok { Cloud_wire.Pass.wanted = { domain; door; box }; email; expires }
          | _ -> corrupt "pass"))
