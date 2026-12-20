open QCheck2

let source seed =
  let state = Random.State.make [| seed |] in
  fun count -> String.init count (fun _ -> Char.chr (Random.State.int state 256))

let named text = match Collab.Person.Name.of_string text with Ok name -> name | Error (`Name _) -> Test.fail_reportf "%S is not a name" text
let registry ?(issued = 0) seed = Devices.Registry.create ~random:(source seed) ~issued ~ledger:[]
let master = Gen.(map (fun bytes -> String.concat "" (List.map (Printf.sprintf "%02x") bytes)) (list_size (return 32) (int_bound 255)))
let code (offer : Devices.Registry.Offer.t) = Devices.Pairing_code.to_string offer.code

let paired = function
  | Ok (paired : Devices.Registry.paired) -> paired
  | Error (`Registry _) -> Test.fail_report "the offer did not redeem"

let refusal = function
  | Ok _ -> None
  | Error (`Registry (refusal : Devices.Registry.refusal)) -> Some refusal

let standing registry (paired : Devices.Registry.paired) =
  Devices.Registry.holder registry (Devices.Credential.to_string paired.credential)

let contains text needle =
  let rec from at = at + String.length needle <= String.length text && (String.sub text at (String.length needle) = needle || from (at + 1)) in
  from 0

let pairing_in ?log home =
  let log = Option.value log ~default:(Result.get_ok (Log.open_ ~dir:(Filename.temp_dir "teaide-pbt-pairing-log" ""))) in
  (log, Devices.Pairing.create ~log ~session:(Protocol.Session_id "pbt") ~dir:home ~project:home)

let minted pairing = match Devices.Pairing.offer pairing ~base:"http://127.0.0.1" ~replaces:None with Ok minted -> minted | Error (`Pairing _) -> Test.fail_report "no offer"

let wrong (minted : Devices.Pairing.minted) = String.map (function 'Z' -> 'Y' | '-' -> '-' | _ -> 'Z') minted.code

let () =
  Pbt.run
    [
      Test.make ~name:"a new code does not clear the wrong codes before it: only a pairing does" ~count:(Pbt.count 200)
        Gen.(triple int (int_range 1 (Devices.Registry.misses - 1)) master)
        (fun (seed, before, master) ->
          let guessed registry offer count = List.init count (fun _ -> refusal (Devices.Registry.redeem registry ~now:1. ~master ~code:(String.map (function 'Z' -> 'Y' | _ -> 'Z') (code offer)) ~name:(named "Phone"))) in
          let renewed = registry seed in
          let first = Devices.Registry.offer renewed ~now:0. ~replaces:None in
          let early = guessed renewed first before in
          let second = Devices.Registry.offer renewed ~now:0. ~replaces:None in
          let late = guessed renewed second (Devices.Registry.misses - before) in
          let cleared = registry seed in
          let one = Devices.Registry.offer cleared ~now:0. ~replaces:None in
          let _ = guessed cleared one before in
          let _ = paired (Devices.Registry.redeem cleared ~now:1. ~master ~code:(code one) ~name:(named "Phone")) in
          let two = Devices.Registry.offer cleared ~now:1. ~replaces:None in
          let after = guessed cleared two (Devices.Registry.misses - 1) in
          List.for_all (fun answer -> answer = Some Devices.Registry.Code_unknown) early
          && List.rev late |> List.hd = Some Devices.Registry.Locked
          && List.for_all (fun answer -> answer = Some Devices.Registry.Code_unknown) after);
      Test.make ~name:"wrong codes typed while no code was live, or longer ago than a code lives, never lock a fresh code" ~count:(Pbt.count 200)
        Gen.(quad int (int_range 0 12) (int_range 1 (Devices.Registry.misses - 1)) (float_range 1. 10_000.))
        (fun (seed, early, before, later) ->
          let registry = registry seed in
          let typo at = refusal (Devices.Registry.redeem registry ~now:at ~master:"m" ~code:"ZZZZ-ZZZZ" ~name:(named "Phone")) in
          let unlive = List.init early (fun _ -> typo 0.) in
          let _ = Devices.Registry.offer registry ~now:1. ~replaces:None in
          let old = List.init before (fun _ -> typo 2.) in
          let start = 2. +. Devices.Registry.lifetime +. later in
          let fresh = Devices.Registry.offer registry ~now:start ~replaces:None in
          let first = typo start in
          let rest = List.init (Devices.Registry.misses - 2) (fun _ -> typo start) in
          let last = typo start in
          List.for_all (fun answer -> answer = Some Devices.Registry.Code_unknown) (unlive @ old @ (first :: rest))
          && last = Some Devices.Registry.Locked
          && refusal (Devices.Registry.redeem registry ~now:start ~master:"m" ~code:(code fresh) ~name:(named "Phone")) = Some Devices.Registry.Code_expired);
      Test.make ~name:"every wrong code is kept: a core that starts on the same home locks after the rest" ~count:(Pbt.count 20)
        Gen.(int_range 1 (Devices.Registry.misses - 1))
        (fun before ->
          let home = Filename.temp_dir "teaide-pbt-pairing" "" in
          let _, first = pairing_in home in
          let offer = minted first in
          let answer pairing = match Devices.Pairing.redeem pairing ~master:"m" ~code:(wrong offer) ~name:"Phone" with Error (`Registry refusal) -> Some refusal | Ok _ | Error _ -> None in
          let early = List.init before (fun _ -> answer first) in
          let _, second = pairing_in home in
          let late = List.init (Devices.Registry.misses - before) (fun _ -> answer second) in
          List.for_all (fun refusal -> refusal = Some Devices.Registry.Code_unknown) early && List.rev late |> List.hd = Some Devices.Registry.Locked);
      Test.make ~name:"only a phone paired through the cloud is bonded, to the bond its pairing wrote, across restarts" ~count:(Pbt.count 20)
        Gen.(pair (string_size ~gen:printable (int_range 1 40)) (string_size ~gen:printable (int_range 1 40)))
        (fun (peer, box) ->
          let home = Filename.temp_dir "teaide-pbt-bond" "" in
          let _, first = pairing_in home in
          let bond credential = { Devices.Registry.peer; box; key = "k:" ^ Devices.Credential.to_string credential } in
          let through = minted first and beside = minted first in
          match
            ( Devices.Pairing.redeem ~bond first ~master:"m" ~code:through.code ~name:"Cloud phone",
              Devices.Pairing.redeem first ~master:"m" ~code:beside.code ~name:"Wi-Fi phone" )
          with
          | Ok (cloud, credential), Ok (wifi, _) ->
              let _, second = pairing_in home in
              Devices.Pairing.bonded second cloud.id = Some (cloud, bond credential) && Devices.Pairing.bonded second wifi.id = None
          | _ -> false);
      Test.make ~name:"one asked code is live at a time, an ask moments after another is turned down, and a name must be a name" ~count:(Pbt.count 20)
        Gen.(pair (string_size ~gen:(char_range 'a' 'z') (int_range 1 20)) (string_size ~gen:(char_range 'a' 'z') (int_range 1 20)))
        (fun (one, other) ->
          let home = Filename.temp_dir "teaide-pbt-ask" "" in
          let log, first = pairing_in home in
          let _, second = pairing_in ~log home in
          let asked pairing name = Result.map (fun (minted : Devices.Pairing.minted) -> minted.pairing) (Devices.Pairing.ask pairing ~base:"http://127.0.0.1" ~name) in
          match (asked first one, asked first other, asked second other, asked second "") with
          | Ok _, Error `Too_soon, Ok latest, Error (`Name _) ->
              List.map (fun (ask : Devices.Pairing.asked) -> (ask.pairing, ask.name)) (Devices.Pairing.asks first) = [ (latest, other) ]
          | _ -> false);
      Test.make ~name:"a code pairs exactly one device, and the credential then names it" ~count:(Pbt.count 300)
        Gen.(triple int (float_bound_inclusive Devices.Registry.lifetime) master)
        (fun (seed, delay, master) ->
          let registry = registry seed in
          let offer = Devices.Registry.offer registry ~now:0. ~replaces:None in
          let first = paired (Devices.Registry.redeem registry ~now:delay ~master ~code:(code offer) ~name:(named "Phone")) in
          let again = Devices.Registry.redeem registry ~now:delay ~master ~code:(code offer) ~name:(named "Other") in
          refusal again = Some Devices.Registry.Code_used
          && (match standing registry first with Some (Paired device) -> device.id = first.device.id | _ -> false)
          && List.length (Devices.Registry.devices registry) = 1);
      Test.make ~name:"a code expires after its lifetime and pairs nothing" ~count:(Pbt.count 300)
        Gen.(triple int (float_range 0.001 100_000.) master)
        (fun (seed, late, master) ->
          let registry = registry seed in
          let offer = Devices.Registry.offer registry ~now:0. ~replaces:None in
          refusal (Devices.Registry.redeem registry ~now:(Devices.Registry.lifetime +. late) ~master ~code:(code offer) ~name:(named "Phone"))
          = Some Devices.Registry.Code_expired
          && Devices.Registry.devices registry = []);
      Test.make ~name:"a replaced code no longer pairs; the new one does" ~count:(Pbt.count 200) Gen.(pair int master) (fun (seed, master) ->
          let registry = registry seed in
          let old = Devices.Registry.offer registry ~now:0. ~replaces:None in
          let fresh = Devices.Registry.offer registry ~now:1. ~replaces:(Some old.pairing) in
          refusal (Devices.Registry.redeem registry ~now:2. ~master ~code:(code old) ~name:(named "Phone")) = Some Devices.Registry.Code_expired
          && refusal (Devices.Registry.redeem registry ~now:2. ~master ~code:(code fresh) ~name:(named "Phone")) = None);
      Test.make ~name:"a code reads back however it is typed: lowercase, without its dash, with O for 0 and I or L for 1" ~count:(Pbt.count 300) Gen.int
        (fun seed ->
          let minted = Devices.Pairing_code.mint (source seed) in
          let shown = Devices.Pairing_code.to_string minted in
          let typed =
            String.map (function '0' -> 'o' | '1' -> 'l' | c -> Char.lowercase_ascii c) (String.concat " " (String.split_on_char '-' shown))
          in
          List.for_all
            (fun text ->
              match Devices.Pairing_code.parse text with
              | Ok parsed -> Option.is_some (Devices.Pairing_code.same parsed minted)
              | Error (`Pairing_code Devices.Pairing_code.Malformed) -> false)
            [ shown; typed; String.concat "" (String.split_on_char '-' shown) ]);
      Test.make ~name:"anything but eight base32 symbols is malformed" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          let symbols = String.concat "" (String.split_on_char '-' (String.concat "" (String.split_on_char ' ' text))) in
          String.length symbols = 8 || Result.is_error (Devices.Pairing_code.parse text));
      Test.make ~name:"revoking a device removes its access and only its access" ~count:(Pbt.count 200)
        Gen.(triple int (int_range 1 5) master)
        (fun (seed, count, master) ->
          let registry = registry seed in
          let all =
            List.init count (fun index ->
                let offer = Devices.Registry.offer registry ~now:(float_of_int index) ~replaces:None in
                paired (Devices.Registry.redeem registry ~now:(float_of_int index) ~master ~code:(code offer) ~name:(named "Phone")))
          in
          let gone = List.nth all (seed land max_int mod count) in
          Result.is_ok (Devices.Registry.revoke registry gone.device.id)
          && standing registry gone = Some (Revoked gone.device.id)
          && refusal (Devices.Registry.revoke registry gone.device.id) = Some (Device_unknown gone.device.id)
          && List.for_all
               (fun (other : Devices.Registry.paired) ->
                 other.device.id = gone.device.id || match standing registry other with Some (Paired device) -> device.id = other.device.id | _ -> false)
               all
          && List.length (Devices.Registry.devices registry) = count - 1);
      Test.make ~name:"a credential never is nor contains the launch token, even when the first draw would" ~count:(Pbt.count 300)
        Gen.(pair int master)
        (fun (seed, master) ->
          let first = ref true in
          let rigged count =
            if !first && count = 32 then begin
              first := false;
              String.init 32 (fun at -> Char.chr (int_of_string ("0x" ^ String.sub master (2 * at) 2)))
            end
            else source seed count
          in
          let credential = Devices.Credential.to_string (Devices.Credential.mint ~random:rigged ~master) in
          credential <> master && not (contains credential master));
      Test.make ~name:"a credential never contains a launch token of any shape, nor a pairing code" ~count:(Pbt.count 300)
        Gen.(pair int (string_size ~gen:(oneof_list [ 'a'; 'b'; 'c'; 'd'; 'e'; 'f'; '0'; '1'; '2'; '9' ]) (int_range 6 64)))
        (fun (seed, master) ->
          let registry = registry seed in
          let offer = Devices.Registry.offer registry ~now:0. ~replaces:None in
          let made = paired (Devices.Registry.redeem registry ~now:0. ~master ~code:(code offer) ~name:(named "Phone")) in
          let credential = Devices.Credential.to_string made.credential in
          not (contains credential master) && not (contains credential (code offer)));
      Test.make ~name:"wrong codes in a row withdraw every live code" ~count:(Pbt.count 200) Gen.(pair int master) (fun (seed, master) ->
          let registry = registry seed in
          let offer = Devices.Registry.offer registry ~now:0. ~replaces:None in
          let wrong = String.map (function 'Z' -> 'Y' | _ -> 'Z') (code offer) in
          let answers = List.init Devices.Registry.misses (fun _ -> refusal (Devices.Registry.redeem registry ~now:1. ~master ~code:wrong ~name:(named "Phone"))) in
          List.rev answers |> List.hd = Some Devices.Registry.Locked
          && List.for_all (fun answer -> answer = Some Devices.Registry.Code_unknown) (List.tl (List.rev answers))
          && refusal (Devices.Registry.redeem registry ~now:1. ~master ~code:(code offer) ~name:(named "Phone")) = Some Devices.Registry.Code_expired);
      Test.make ~name:"device ids follow every id issued before, and never repeat" ~count:(Pbt.count 200)
        Gen.(triple int (int_range 0 50) (int_range 1 4))
        (fun (seed, issued, count) ->
          let registry = registry ~issued seed in
          let ids =
            List.init count (fun index ->
                let offer = Devices.Registry.offer registry ~now:(float_of_int index) ~replaces:None in
                let (Protocol.Device_id id) = (paired (Devices.Registry.redeem registry ~now:(float_of_int index) ~master:"m" ~code:(code offer) ~name:(named "Phone"))).device.id in
                id)
          in
          ids = List.init count (fun index -> Printf.sprintf "d%d" (issued + index + 1)));
      Test.make ~name:"the ledger restores who holds which credential, and the fingerprints are never the credentials" ~count:(Pbt.count 200)
        Gen.(triple int (int_range 1 4) master)
        (fun (seed, count, master) ->
          let registry = registry seed in
          let all =
            List.init count (fun index ->
                let offer = Devices.Registry.offer registry ~now:(float_of_int index) ~replaces:None in
                paired (Devices.Registry.redeem registry ~now:(float_of_int index) ~master ~code:(code offer) ~name:(named "Phone")))
          in
          ignore (Devices.Registry.revoke registry (List.hd all).device.id);
          let restored = Devices.Registry.create ~random:(source (seed + 1)) ~issued:count ~ledger:(Devices.Registry.ledger registry) in
          List.for_all (fun made -> standing restored made = standing registry made) all
          && List.for_all
               (fun (_, fingerprint) ->
                 let stored = Devices.Credential.fingerprint_to_string fingerprint in
                 List.for_all (fun (made : Devices.Registry.paired) -> not (contains stored (Devices.Credential.to_string made.credential))) all)
               (Devices.Registry.ledger registry));
      Test.make ~name:"the Wi-Fi switch is the machine's: every core of the home reads the last one set, at the pinned address" ~count:(Pbt.count 100)
        ~print:(fun (port, steps) -> Printf.sprintf "port %d: %s" port (String.concat " " (List.map (fun (core, on) -> Printf.sprintf "%d:%s" core (match on with `On -> "on" | `Off -> "off")) steps)))
        Gen.(pair (int_range 1024 65535) (list_size (int_range 0 12) (pair (int_bound 1) (oneof_list [ `On; `Off ]))))
        (fun (port, steps) ->
          let home = Filename.temp_dir "teaide-wifi-" "" in
          let lan = Result.get_ok (Devices.Lan.parse (Printf.sprintf "192.168.7.20:%d" port)) in
          let cores = Array.init 2 (fun _ -> Devices.Wifi.create ~home ~pinned:(Some lan)) in
          let read (standing : Devices.Wifi.standing) =
            match standing with
            | Opened { port = opened; _ } when opened = port -> `On
            | Closed { port = closed; _ } when closed = port -> `Off
            | Opened _ | Closed _ | Unavailable _ -> Test.fail_reportf "the switch left the pinned port %d" port
          in
          let last =
            List.fold_left
              (fun _ (core, on) ->
                match Devices.Wifi.set cores.(core) (match on with `On -> Protocol.Wifi_on | `Off -> Protocol.Wifi_off) with
                | Ok standing -> read standing
                | Error (`Wifi _) -> Test.fail_report "the switch was not kept")
              `Off steps
          in
          Array.for_all (fun core -> read (Devices.Wifi.standing core) = last) cores
          && read (Devices.Wifi.standing (Devices.Wifi.create ~home ~pinned:(Some lan))) = last);
    ]
