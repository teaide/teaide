open QCheck2
open Cloud_wire
open Cloud_server

let get what = function Some value -> value | None -> failwith what
let name text = get "name" (Name.of_string text)
let email text = get "email" (Email.of_string text)
let acme = get "domain" (Domain.of_string "acme.example")
let random = Cloud_seal.Entropy.octets
let door = get "door" (Door.Id.of_string "0123456789abcdef")
let box () = get "box" (Public_key.Box.of_octets (random 32))

let with_store run =
  let path = Filename.temp_file "teaide-cloud-companies" ".sqlite" in
  let store = Result.get_ok (Store.open_ path) in
  Fun.protect
    ~finally:(fun () ->
      Store.close store;
      Sys.remove path)
    (fun () -> run store)

let signed store ~now who mail = (Result.get_ok (Store.sign_in store ~now ~random ?mail (Identity.Dev (name who)) ~name:(name who))).account.id

(** Sets Acme up as [who]: the record the server named is in the domain, whose Microsoft tenant is [tenant]. *)
let founded store ~now ?tenant who =
  match Store.found store ~random who { name = name "Acme"; email = email "greg@acme.example" } with
  | Ok (Proving { record; _ }) ->
      Store.looked store ~now ~random who (Directory.proven acme ~record { texts = [ "v=spf1"; record ]; servers = []; tenant })
  | other -> other

let voucher = Gen.oneof_list [ Mail.Workspace; Tenant "ours"; Tenant "theirs"; Own_sign_in; Nobody ]

let passes =
  Test.make ~name:"a pass goes to an address at the domain, vouched for by whoever may, signed in lately, and reads back as it was asked until it runs out" ~count:(Pbt.count 200)
    ~print:Print.(fun (((address, voucher), tenant), (age, later)) -> Printf.sprintf "%s by %s, tenant %s, %g s ago, read %g s later" address (fst (Mail.voucher_to_parts voucher)) (option string tenant) age later)
    Gen.(
      pair
        (pair (pair (oneof_list [ "asya@acme.example"; "Asya@ACME.example"; "asya@example.com"; "asya@acme.example.com"; "asya@sub.acme.example" ]) voucher) (oneof_list [ None; Some "ours" ]))
        (pair (float_range 0. (2. *. Store.work_lifetime)) (float_range 0. (2. *. Store.pass_lifetime))))
    (fun (((address, voucher), tenant), (age, later)) ->
      with_store (fun store ->
          let owner = signed store ~now:0. "Greg" None in
          let there = founded store ~now:0. ?tenant owner in
          let guest = signed store ~now:10. "Asya" (Some { Mail.email = email address; voucher }) in
          let wanted = { Pass.domain = acme; door; box = box () } in
          let at_work =
            Domain.equal acme (Email.domain (email address))
            && match voucher with Workspace | Own_sign_in -> true | Tenant held -> Some held = tenant | Nobody -> false
          in
          Result.is_ok there
          &&
          match (Store.pass store ~now:(10. +. age) ~random guest wanted, at_work, age < Store.work_lifetime) with
          | Ok pass, true, true -> (
              match (Store.pass_held store ~now:(10. +. age +. later) pass, later < Store.pass_lifetime) with
              | Ok held, true -> held.wanted.door = door && Public_key.Box.to_octets held.wanted.box = Public_key.Box.to_octets wanted.box && Email.to_string held.email = Email.to_string (email address)
              | Error (`Store (Refused Pass_unknown)), false -> true
              | _ -> false)
          | Error (`Store (Refused (Outside_company { signed = Some signed; _ }))), false, _ -> Email.to_string signed = Email.to_string (email address)
          | Error (`Store (Refused Sign_in_stale)), true, false -> true
          | _ -> false))

let proving =
  Test.make ~name:"a domain is proven by exactly its own record, by one account, and its founder runs the company" ~count:(Pbt.count 100)
    ~print:Print.(list string)
    Gen.(list_size (int_range 0 4) (oneof_list [ "v=spf1 -all"; "teaide-domain="; "teaide-domain=0000-0000-0000"; "RECORD"; "RECORD " ]))
    (fun texts ->
      with_store (fun store ->
          let greg = signed store ~now:0. "Greg" None and mallory = signed store ~now:0. "Mallory" None in
          let founding = { Company.name = name "Acme"; email = email "greg@acme.example" } in
          match (Store.found store ~random greg founding, Store.found store ~random mallory founding) with
          | Ok (Proving { record; looked = Not_yet; _ }), Ok (Proving { record = hers; _ }) -> (
              let texts = List.map (fun text -> String.concat record (String.split_on_char '~' (match text with "RECORD" -> "~" | "RECORD " -> "~ " | text -> text))) texts in
              let found = Directory.proven acme ~record { texts; servers = []; tenant = None } in
              let again = Store.found store ~random greg founding in
              (not (String.equal record hers))
              && (match again with Ok (Proving { record = same; _ }) -> String.equal same record | _ -> false)
              && Option.is_some found = List.mem record texts
              &&
              match (Store.looked store ~now:5. ~random greg found, found) with
              | Ok (Proving { looked = Missing; _ }), None -> true
              | Ok (Inside { seat = Admin [ You _ ]; company = { rule = Unless_chosen; since = 5.; _ } }), Some _ -> (
                  match (Store.company store mallory, Store.found store ~random mallory founding) with
                  | Ok (Proving _), Error (`Store (Refused (Domain_taken _))) -> true
                  | _ -> false)
              | _ -> false)
          | _ -> false))

let running =
  Test.make ~name:"only an admin sets the rule or adds one, and an awaited address becomes an admin when its person signs in at work" ~count:(Pbt.count 60)
    ~print:(fun (before, voucher) -> Printf.sprintf "%s, %s" (match before with `Before -> "signed in before" | `After -> "signs in after") (fst (Mail.voucher_to_parts voucher)))
    Gen.(pair (oneof_list [ `Before; `After ]) voucher)
    (fun (order, voucher) ->
      with_store (fun store ->
          let greg = signed store ~now:0. "Greg" None in
          let there = founded store ~now:0. ~tenant:"ours" greg in
          let asya () = signed store ~now:1. "Asya" (Some { Mail.email = email "Asya@acme.example"; voucher }) in
          let add () = Store.add_admin store ~now:2. greg (email "asya@acme.example") in
          let outside = Store.add_admin store ~now:2. greg (email "asya@example.com") in
          let added, asya =
            match order with
            | `Before ->
                let asya = asya () in
                (add (), asya)
            | `After ->
                let added = add () in
                (added, asya ())
          in
          let at_work = match voucher with Mail.Workspace | Own_sign_in | Tenant "ours" -> true | Tenant _ | Nobody -> false in
          Result.is_ok there && Result.is_ok added
          && (match outside with Error (`Store (Store.Refused (Outside_company _))) -> true | _ -> false)
          &&
          match (Store.rule store asya Only_company, at_work) with
          | Ok (Inside { company = { rule = Only_company; _ }; seat = Admin admins }), true -> List.length admins = 2
          | Error (`Store (Refused No_company)), false -> true
          | _ -> false))

let wire =
  Test.make ~name:"a standing reads back as it was written" ~count:(Pbt.count 200)
    ~print:(fun standing -> Yojson.Safe.to_string (Company.standing_to_json standing))
    Gen.(
      let person = map name (oneof_list [ "Greg"; "Ася"; "O'Neil" ]) and address = map email (oneof_list [ "greg@acme.example"; "a.b+c@x.co" ]) in
      let admin = oneof [ map (fun name -> Company.You name) person; map (fun name -> Company.Person name) person; map (fun email -> Company.Awaited email) address ] in
      oneof
        [
          return Company.Outside;
          map3 (fun name email looked -> Company.Proving { name; email; record = "teaide-domain=4k7q-m2xv-9tnb"; looked }) person address (oneof_list [ Company.Not_yet; Missing ]);
          map3
            (fun name rule seat -> Company.Inside { company = { id = Company.Id.fresh random; name; domain = acme; since = 1.5; rule }; seat })
            person
            (oneof_list [ Company.Unless_chosen; Only_company ])
            (oneof [ return Company.Colleague; map (fun admins -> Company.Admin admins) (list_size (int_range 0 3) admin) ]);
        ])
    (fun standing -> Company.standing_of_json (Company.standing_to_json standing) = Ok standing)

let fitting =
  Test.make ~name:"a pass opens the one door, for the one box key and the one company it was given for, until it runs out" ~count:(Pbt.count 100)
    Gen.(quad (oneof_list [ `Same; `Other ]) (oneof_list [ `Same; `Other ]) (oneof_list [ `Same; `Other ]) (int_range (-2) 2))
    (fun (domains, doors, boxes, left) ->
      let wanted n =
        let at which = match (n, which) with `Given, _ | `Shown, `Same -> 1 | `Shown, `Other -> 2 in
        {
          Cloud_wire.Pass.domain = Option.get (Cloud_wire.Domain.of_string (Printf.sprintf "acme%d.example" (at domains)));
          door = Option.get (Cloud_wire.Door.Id.of_string (String.make 16 (Char.chr (0x30 + at doors))));
          box = Option.get (Cloud_wire.Public_key.Box.of_octets (String.make 32 (Char.chr (at boxes))));
        }
      in
      let held = { Cloud_wire.Pass.wanted = wanted `Given; email = email "asya@acme.example"; expires = 100. +. float_of_int left } in
      Option.is_some (Cloud_wire.Pass.fits ~now:100. (wanted `Shown) held) = (left > 0 && List.for_all (fun which -> which = `Same) [ domains; doors; boxes ]))

let () = Pbt.run [ passes; fitting; proving; running; wire ]
