open QCheck2
open Cloud_wire

(** One step a person or an attacker takes against the store. *)
type step =
  | Sign_in of string
  | Enrol of string
  | Revoke of int  (** The [n]th device ever enrolled, live or not. *)
  | Prove of int * proving
  | Expire  (** Time jumps past every challenge and device session. *)

(** How a device answers its challenge. *)
and proving = Honest | Other_key | Replayed | Another_device

(** What the model expects of one enrolled device. *)
type enrolled = { device : Device.t; keys : Cloud_seal.Keys.t; mutable standing : standing; mutable sessions : (Session.device Session.t * float) list }

and standing = Live | Revoked

let one_account =
  Test.make ~name:"each identity keeps one account of its own; only the first account's live devices are listed, sign in and keep sessions" ~count:(Pbt.count 60)
    ~print:(fun steps ->
      let show =
        function
          | Sign_in name -> "sign-in " ^ name
          | Enrol name -> "enrol " ^ name
          | Revoke nth -> Printf.sprintf "revoke #%d" nth
          | Prove (nth, proving) -> Printf.sprintf "prove #%d %s" nth (match proving with Honest -> "honestly" | Other_key -> "with another key" | Replayed -> "twice" | Another_device -> "as another device")
          | Expire -> "expire"
      in
      String.concat "; " (List.map show steps))
    Gen.(
      list_size (int_range 1 30)
        (oneof_weighted
           [
             (3, map (fun name -> Sign_in name) (oneof_list [ "Gleb"; "Gleb"; "Mallory"; "gleb" ]));
             (4, map (fun name -> Enrol name) (oneof_list [ "Mac"; "iPhone"; "iPad" ]));
             (2, map (fun nth -> Revoke nth) (int_range 0 5));
             (5, map2 (fun nth proving -> Prove (nth, proving)) (int_range 0 5) (oneof_list [ Honest; Honest; Other_key; Replayed; Another_device ]));
             (1, return Expire);
           ]))
    (fun steps ->
      let path = Filename.temp_file "teaide-cloud-store" ".sqlite" in
      let store = Result.get_ok (Cloud_server.Store.open_ path) in
      let now = ref 1_000_000. in
      let owner = ref None and accounts = ref [] and enrolled = ref [] in
      let failed = ref [] in
      let expect label holds = match holds with true -> () | false -> failed := label :: !failed in
      let refused problem = function Error (`Store (Cloud_server.Store.Refused found)) -> Problem.code found = Problem.code problem | Ok _ | Error _ -> false in
      let nth n = List.nth_opt (List.rev !enrolled) n in
      let session_of (entry : enrolled) proof =
        Result.map
          (fun (answer : Proof.answer) ->
            entry.sessions <- (answer.session, answer.expires) :: entry.sessions;
            answer)
          (Cloud_server.Store.prove store ~now:!now ~random:Cloud_seal.Entropy.octets proof)
      in
      let answer (entry : enrolled) keys =
        Result.map
          (fun challenge -> { Proof.device = entry.device.id; challenge; signature = Cloud_seal.Keys.sign keys (Challenge.statement ~device:entry.device.id challenge) })
          (Cloud_server.Store.challenge store ~now:!now ~random:Cloud_seal.Entropy.octets entry.device.id)
      in
      List.iter
        (fun step ->
          match step with
          | Sign_in name -> (
              let named = Option.get (Name.of_string name) in
              let signed = Cloud_server.Store.sign_in store ~now:!now ~random:Cloud_seal.Entropy.octets (Identity.Dev named) ~name:named in
              match (List.assoc_opt name !accounts, signed) with
              | None, Ok answer ->
                  expect "a new identity gets a new account" (List.for_all (fun (_, (other : Account.t)) -> not (Account.Id.equal other.id answer.account.id)) !accounts);
                  accounts := (name, answer.account) :: !accounts;
                  if Option.is_none !owner then owner := Some (name, answer.account)
              | Some (account : Account.t), Ok answer -> expect "the same identity gets the same account" (Account.Id.equal account.id answer.account.id && answer.via = Via.Local)
              | _, Error (`Store (Cloud_server.Store.Unavailable report)) -> expect ("a sign-in by name always signs in: " ^ report) false
              | _, Error _ -> expect "a sign-in by name always signs in" false)
          | Enrol name ->
              Option.iter
                (fun (_, account) ->
                  let keys = Cloud_seal.Keys.generate () in
                  let asked = { Enrol.name = Option.get (Name.of_string name); sign = Cloud_seal.Keys.sign_key keys; box = Cloud_seal.Keys.box_key keys; kind = Some Computer } in
                  let taken = List.exists (fun entry -> entry.standing = Live && Name.equal entry.device.name asked.name) !enrolled in
                  match (Cloud_server.Store.enrol store ~now:!now ~random:Cloud_seal.Entropy.octets account asked, taken) with
                  | Ok device, false -> enrolled := { device; keys; standing = Live; sessions = [] } :: !enrolled
                  | refusal, true -> expect "a live device's name is taken" (refused (Device_name_taken asked.name) refusal)
                  | Error _, false -> expect "a free name enrols" false)
                !owner
          | Revoke n ->
              Option.iter
                (fun ((_, (account : Account.t)), entry) ->
                  match (Cloud_server.Store.revoke store ~now:!now account.id entry.device.id, entry.standing) with
                  | Ok _, Live -> entry.standing <- Revoked
                  | refusal, Revoked -> expect "revoking twice finds no live device" (refused Device_unknown refusal)
                  | Error _, Live -> expect "a live device revokes" false)
                (Option.bind !owner (fun owner -> Option.map (fun entry -> (owner, entry)) (nth n)))
          | Prove (n, proving) ->
              Option.iter
                (fun entry ->
                  match (entry.standing, proving) with
                  | Revoked, _ -> expect "a revoked device gets no challenge" (refused Device_revoked (answer entry entry.keys))
                  | Live, Honest -> expect "an honest answer opens a session" (Result.is_ok (Result.bind (answer entry entry.keys) (session_of entry)))
                  | Live, Other_key ->
                      expect "a signature by another key is refused"
                        (refused Signature_invalid (Result.bind (answer entry (Cloud_seal.Keys.generate ())) (Cloud_server.Store.prove store ~now:!now ~random:Cloud_seal.Entropy.octets)))
                  | Live, Replayed ->
                      Result.iter
                        (fun proof ->
                          expect "the first answer counts" (Result.is_ok (session_of entry proof));
                          expect "a used challenge is gone" (refused Challenge_unknown (Cloud_server.Store.prove store ~now:!now ~random:Cloud_seal.Entropy.octets proof)))
                        (answer entry entry.keys)
                  | Live, Another_device ->
                      Result.iter
                        (fun (proof : Proof.t) ->
                          let stolen = { proof with device = Device.Id.fresh Cloud_seal.Entropy.octets } in
                          expect "a challenge answered for an unknown device is refused" (refused Device_unknown (Cloud_server.Store.prove store ~now:!now ~random:Cloud_seal.Entropy.octets stolen)))
                        (answer entry entry.keys))
                (nth n)
          | Expire -> now := !now +. Float.max Cloud_server.Store.challenge_lifetime Cloud_server.Store.device_session_lifetime +. 1.)
        steps;
      Option.iter
        (fun (_, (account : Account.t)) ->
          let live = List.filter_map (fun entry -> match entry.standing with Live -> Some (Device.Id.to_string entry.device.id) | Revoked -> None) !enrolled in
          let listed = Result.map (List.map (fun (device : Device.t) -> Device.Id.to_string device.id)) (Cloud_server.Store.devices store account.id) in
          expect "exactly the live devices are listed" (Result.fold ~ok:(fun listed -> List.sort compare listed = List.sort compare live) ~error:(fun _ -> false) listed);
          expect "no other account has devices" (Result.fold ~ok:(fun listed -> listed = []) ~error:(fun _ -> false) (Cloud_server.Store.devices store (Account.Id.fresh Cloud_seal.Entropy.octets))))
        !owner;
      List.iter
        (fun entry ->
          List.iter
            (fun (session, expires) ->
              match (entry.standing, Cloud_server.Store.principal store ~now:!now (Session.Device session)) with
              | Live, Ok (Member member) ->
                  expect "a session names its device and its account"
                    (Device.Id.equal member.device.id entry.device.id
                    && Option.fold ~none:false ~some:(fun (_, (account : Account.t)) -> Account.Id.equal account.id member.account) !owner)
              | Live, refusal -> expect "only an expired session lapses" (!now >= expires && refused Unauthenticated refusal)
              | Revoked, refusal -> expect "a revoked device's session never authenticates" (refused Unauthenticated refusal))
            entry.sessions)
        !enrolled;
      Cloud_server.Store.close store;
      Sys.remove path;
      match !failed with [] -> true | failed -> Test.fail_reportf "%s" (String.concat "; " (List.rev failed)))

let one_device_per_key =
  Test.make ~name:"any number of enrolments with one key leave exactly one live device for it, under its first name" ~count:(Pbt.count 40)
    ~print:Print.(list (pair int string))
    Gen.(list_size (int_range 1 12) (pair (int_range 0 2) (oneof_list [ "Mac"; "Mac"; "iPhone"; "iPad" ])))
    (fun enrolments ->
      let path = Filename.temp_file "teaide-cloud-store" ".sqlite" in
      let store = Result.get_ok (Cloud_server.Store.open_ path) in
      let random = Cloud_seal.Entropy.octets in
      let account = (Result.get_ok (Cloud_server.Store.sign_in store ~now:1. ~random (Identity.Dev (Option.get (Name.of_string "Gleb"))) ~name:(Option.get (Name.of_string "Gleb")))).account in
      let keys = Array.init 3 (fun _ -> Cloud_seal.Keys.generate ()) in
      let sign nth = Public_key.Sign.to_octets (Cloud_seal.Keys.sign_key keys.(nth)) in
      let answers =
        List.mapi
          (fun index (nth, name) ->
            ( index,
              nth,
              Cloud_server.Store.enrol store ~now:2. ~random account
                { Enrol.name = Option.get (Name.of_string name); sign = Cloud_seal.Keys.sign_key keys.(nth); box = Cloud_seal.Keys.box_key keys.(nth); kind = None } ))
          enrolments
      in
      let live = Result.get_ok (Cloud_server.Store.devices store account.id) in
      Cloud_server.Store.close store;
      Sys.remove path;
      let first nth = List.find_map (fun (index, asked, answer) -> match (asked = nth, answer) with true, Ok (device : Device.t) -> Some (index, device) | _ -> None) answers in
      List.for_all
        (fun (index, nth, answer) ->
          let keyed = List.filter (fun (device : Device.t) -> String.equal (Public_key.Sign.to_octets device.sign) (sign nth)) live in
          match (answer, first nth, keyed) with
          | Ok (device : Device.t), Some (_, (earliest : Device.t)), [ only ] ->
              Device.Id.equal device.id earliest.id && Device.Id.equal only.id earliest.id && Name.equal device.name earliest.name
          | Error (`Store (Cloud_server.Store.Refused (Device_name_taken _))), Some (enrolled, (earliest : Device.t)), [ only ] -> index < enrolled && Device.Id.equal only.id earliest.id
          | Error (`Store (Cloud_server.Store.Refused (Device_name_taken _))), None, [] -> true
          | Ok _, _, _ | Error _, _, _ -> false)
        answers)

let kind_survives =
  Test.make ~name:"a device keeps the kind its first enrolment recorded through any re-enrolment with its key; a database made before kinds opens twice and reads unknown"
    ~count:(Pbt.count 40)
    ~print:Print.(list (pair int (option string)))
    Gen.(list_size (int_range 1 12) (pair (int_range 0 2) (option (oneof_list [ "phone"; "computer" ]))))
    (fun enrolments ->
      let path = Filename.temp_file "teaide-cloud-store" ".sqlite" in
      let before = Sqlite3.db_open path in
      let made =
        Sqlite3.exec before
          "CREATE TABLE devices (id TEXT PRIMARY KEY, account TEXT NOT NULL, name TEXT NOT NULL, sign_key TEXT NOT NULL, box_key TEXT NOT NULL, enrolled REAL NOT NULL, revoked REAL, FOREIGN KEY (account) REFERENCES account (id))"
      in
      ignore (Sqlite3.db_close before);
      Cloud_server.Store.close (Result.get_ok (Cloud_server.Store.open_ path));
      let store = Result.get_ok (Cloud_server.Store.open_ path) in
      let random = Cloud_seal.Entropy.octets in
      let account = (Result.get_ok (Cloud_server.Store.sign_in store ~now:1. ~random (Identity.Dev (Option.get (Name.of_string "Gleb"))) ~name:(Option.get (Name.of_string "Gleb")))).account in
      let keys = Array.init 3 (fun _ -> Cloud_seal.Keys.generate ()) and names = [| "Mac"; "iPhone"; "iPad" |] in
      let recorded = Array.make 3 None in
      let answered =
        List.for_all
          (fun (nth, kind) ->
            let kind = Option.bind kind Kind.of_string in
            recorded.(nth) <- Option.fold ~none:kind ~some:Option.some recorded.(nth);
            match
              Cloud_server.Store.enrol store ~now:2. ~random account
                { Enrol.name = Option.get (Name.of_string names.(nth)); sign = Cloud_seal.Keys.sign_key keys.(nth); box = Cloud_seal.Keys.box_key keys.(nth); kind }
            with
            | Ok (device : Device.t) -> device.kind = recorded.(nth)
            | Error _ -> false)
          enrolments
      in
      let live = Result.get_ok (Cloud_server.Store.devices store account.id) in
      Cloud_server.Store.close store;
      Sys.remove path;
      made = Sqlite3.Rc.OK && answered
      && List.for_all
           (fun (device : Device.t) ->
             Option.fold ~none:false
               ~some:(fun nth -> device.kind = recorded.(nth))
               (List.find_opt (fun nth -> String.equal (Public_key.Sign.to_octets device.sign) (Public_key.Sign.to_octets (Cloud_seal.Keys.sign_key keys.(nth)))) [ 0; 1; 2 ]))
           live)

let carried =
  Test.make ~name:"a v0 database's one account moves into accounts: the same name signs in to it again, with its devices" ~count:(Pbt.count 10)
    Gen.(oneof_list [ "Gleb"; "Anna"; "Mallory" ])
    (fun other ->
      let path = Filename.temp_file "teaide-cloud-store" ".sqlite" in
      let before = Sqlite3.db_open path in
      let made =
        List.map (Sqlite3.exec before)
          [
            "CREATE TABLE account (slot INTEGER PRIMARY KEY CHECK (slot = 1), id TEXT NOT NULL UNIQUE, name TEXT NOT NULL, created REAL NOT NULL)";
            "CREATE TABLE identities (provider TEXT NOT NULL, subject TEXT NOT NULL, account TEXT NOT NULL, PRIMARY KEY (provider, subject))";
            "INSERT INTO account VALUES (1, 'a_0123456789abcdef0123456789abcdef', 'Gleb', 1.0)";
            "INSERT INTO identities VALUES ('dev', 'Gleb', 'a_0123456789abcdef0123456789abcdef')";
          ]
      in
      ignore (Sqlite3.db_close before);
      let store = Result.get_ok (Cloud_server.Store.open_ path) in
      let sign name = Cloud_server.Store.sign_in store ~now:2. ~random:Cloud_seal.Entropy.octets (Identity.Dev (Option.get (Name.of_string name))) ~name:(Option.get (Name.of_string name)) in
      let gleb = sign "Gleb" and someone = sign other in
      Cloud_server.Store.close store;
      Sys.remove path;
      List.for_all (fun rc -> rc = Sqlite3.Rc.OK) made
      && (match (gleb, someone) with
         | Ok gleb, Ok someone ->
             Account.Id.to_string gleb.account.id = "a_0123456789abcdef0123456789abcdef"
             && Account.Id.equal gleb.account.id someone.account.id = (other = "Gleb")
         | _ -> false))

let () = Pbt.run [ one_account; one_device_per_key; kind_survives; carried ]
