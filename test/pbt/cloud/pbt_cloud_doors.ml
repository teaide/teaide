open QCheck2
open Cloud_wire

let account = Account.Id.fresh Cloud_seal.Entropy.octets

let member name =
  let keys = Cloud_seal.Keys.generate () in
  {
    Cloud_server.Member.account;
    device = { Device.id = Device.Id.fresh Cloud_seal.Entropy.octets; name = Option.get (Name.of_string name); sign = Cloud_seal.Keys.sign_key keys; box = Cloud_seal.Keys.box_key keys; kind = Some Computer };
  }

let mac = member "Mac" and phone = member "iPhone"
let plenty = { Cloud_server.Limit.rate = 1e12; burst = 1e12 }
let origin = Option.get (Origin.of_string "http://127.0.0.1:4000")
let hex octets = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq octets)))
let invite secret = Option.get (Cloud_seal.Invited.of_digest Digestif.SHA256.(to_hex (digest_string secret)))
let secrets = List.init 3 (fun _ -> hex (Cloud_seal.Entropy.octets 32))
let ids = List.init 3 (fun _ -> Option.get (Door.Id.of_string (hex (Cloud_seal.Entropy.octets 8))))
let door n ~expires = { Door.id = List.nth ids n; lock = Cloud_seal.Invited.lock (Cloud_seal.Invited.key (invite (List.nth secrets n))); expires }
let key n = Cloud_seal.Invited.key (invite (List.nth secrets n))
let stream () = Stream.Id.fresh Cloud_seal.Entropy.octets
let link (link : Cloud_server.Hub.link) = (link :> int)

let served doors =
  let hub, serving, _ = Cloud_server.Hub.join (Cloud_server.Hub.empty plenty) mac in
  let hub, _ = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = []; doors }) in
  (hub, serving)

let gate =
  Test.make ~name:"a guest's link opens only to the Mac that serves a live door its key fits" ~count:(Pbt.count 300)
    Gen.(quad (oneof_list [ `Mac; `Phone ]) (int_range 0 2) (int_range 0 2) (oneof_list [ `Live; `Lapsed ]))
    (fun (host, at, shown, lapsing) ->
      let hub, _ = served [ door 0 ~expires:(match lapsing with `Live -> 100. | `Lapsed -> -1.); door 1 ~expires:100. ] in
      let visit = { Door.host = (match host with `Mac -> mac | `Phone -> phone).device.id; door = List.nth ids at; key = key shown } in
      let opens = host = `Mac && at = shown && (at = 1 || (at = 0 && lapsing = `Live)) in
      Option.is_some (Cloud_server.Hub.visit hub ~now:0. visit) = opens)

let routed =
  Test.make
    ~name:"a guest's stream reaches only its Mac, as a visit through its door; it hears no presence; a Mac that stops serving a door closes its guests at once"
    ~count:(Pbt.count 200)
    Gen.(pair (pair bool bool) (list_size (int_range 0 6) (string_size ~gen:char (int_range 0 80))))
    (fun ((keeps_first, keeps_second), frames) ->
      let failed = ref [] in
      let expect label holds = match holds with true -> () | false -> failed := label :: !failed in
      let hub, serving = served [ door 0 ~expires:100.; door 1 ~expires:100. ] in
      let hub, other, _ = Cloud_server.Hub.join hub phone in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. other (Serve { origin; candidates = []; doors = [] }) in
      let visit n = { Door.host = mac.device.id; door = List.nth ids n; key = key n } in
      let hub, first, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. (visit 0)) in
      let hub, second, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. (visit 1)) in
      let guests = [ link first; link second ] in
      let quiet actions = List.for_all (function Cloud_server.Hub.Send { link = told; message = Presence _ } -> not (List.mem (link told) guests) | Send _ | Drop _ -> true) actions in
      let s0 = stream () and s1 = stream () and s2 = stream () in
      let hub, opened = Cloud_server.Hub.hear hub ~now:0. first (Open { stream = s0; peer = mac.device.id }) in
      expect "the Mac hears a visit through the first door"
        (opened = [ Send { link = serving; message = Visited { stream = s0; door = List.nth ids 0 } } ]);
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. second (Open { stream = s1; peer = mac.device.id }) in
      let hub, astray = Cloud_server.Hub.hear hub ~now:0. first (Open { stream = s2; peer = phone.device.id }) in
      expect "a guest reaches no other device of the account"
        (List.for_all (function Cloud_server.Hub.Send { link = told; _ } -> link told = link first | Drop _ -> false) astray);
      let hub, serves = Cloud_server.Hub.hear hub ~now:0. first (Serve { origin; candidates = []; doors = [ door 2 ~expires:100. ] }) in
      expect "a guest serves no core" (List.for_all (function Cloud_server.Hub.Send { message = Refused (Malformed _); _ } -> true | Send _ | Drop _ -> false) serves);
      let hub =
        List.fold_left
          (fun hub data ->
            let hub, carried = Cloud_server.Hub.hear hub ~now:0. first (Frame { stream = s0; data }) in
            expect "a guest's frame reaches its Mac unchanged" (carried = [ Send { link = serving; message = Frame { stream = s0; data } } ]);
            let hub, back = Cloud_server.Hub.hear hub ~now:0. serving (Frame { stream = s0; data }) in
            expect "the Mac's frame reaches its guest unchanged" (back = [ Send { link = first; message = Frame { stream = s0; data } } ]);
            expect "no presence reaches a guest" (quiet carried && quiet back);
            hub)
          hub frames
      in
      let kept = List.filter_map (fun (keep, n) -> match keep with true -> Some (door n ~expires:100.) | false -> None) [ (keeps_first, 0); (keeps_second, 1) ] in
      let _, announced = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = []; doors = kept }) in
      let dropped = List.filter_map (function Cloud_server.Hub.Drop told -> Some (link told) | Send _ -> None) announced in
      let told_closed = List.filter_map (function Cloud_server.Hub.Send { link = told; message = Refused Door_closed } -> Some (link told) | Send _ | Drop _ -> None) announced in
      let shut = List.filter_map (fun (keep, guest) -> match keep with true -> None | false -> Some (link guest)) [ (keeps_first, first); (keeps_second, second) ] in
      expect "exactly the guests of the doors it stopped serving are told and dropped" (List.sort compare dropped = List.sort compare shut && List.sort compare told_closed = List.sort compare shut);
      expect "their streams close at the Mac"
        (List.for_all
           (fun (keep, s) -> keep || List.exists (function Cloud_server.Hub.Send { link = told; message = Closed { stream } } -> link told = link serving && Stream.Id.equal stream s | Send _ | Drop _ -> false) announced)
           [ (keeps_first, s0); (keeps_second, s1) ]);
      expect "no presence reaches a guest" (quiet announced);
      match !failed with [] -> true | labels -> Test.fail_report (String.concat "; " (List.sort_uniq compare labels)))

let bounded =
  Test.make ~name:"a door that runs out closes its guests at their next word; a door takes 4 guests, a guest 32 streams; a guest spends its own bucket, never its host's"
    ~count:(Pbt.count 50) Gen.(int_range 1 60)
    (fun extra ->
      let failed = ref [] in
      let expect label holds = match holds with true -> () | false -> failed := label :: !failed in
      let visit = { Door.host = mac.device.id; door = List.nth ids 0; key = key 0 } in
      let hub, _ = served [ door 0 ~expires:100. ] in
      let hub, guest, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      let _, late = Cloud_server.Hub.hear hub ~now:(100. +. float_of_int extra) guest (Open { stream = stream (); peer = mac.device.id }) in
      expect "past its expiry the guest is told and dropped"
        (List.exists (function Cloud_server.Hub.Send { link = told; message = Refused Door_closed } -> link told = link guest | Send _ | Drop _ -> false) late
        && List.exists (function Cloud_server.Hub.Drop told -> link told = link guest | Send _ -> false) late);
      let hub, _, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      let hub, _, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      let hub, _, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      expect "a fifth guest at one door is turned away" (Option.is_none (Cloud_server.Hub.visit hub ~now:0. visit));
      let _, refusals =
        List.fold_left
          (fun (hub, refusals) _ ->
            let hub, actions = Cloud_server.Hub.hear hub ~now:0. guest (Open { stream = stream (); peer = mac.device.id }) in
            (hub, refusals + List.length (List.filter (function Cloud_server.Hub.Send { message = Refused Streams_full; _ } -> true | Send _ | Drop _ -> false) actions)))
          (hub, 0)
          (List.init (32 + extra) Fun.id)
      in
      expect "past 32 streams each Open is refused" (refusals = extra);
      let tight = { Cloud_server.Limit.rate = 0.; burst = 8192. } in
      let hub, serving, _ = Cloud_server.Hub.join (Cloud_server.Hub.empty tight) mac in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = []; doors = [ door 0 ~expires:100. ] }) in
      let hub, flooding, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      let s = stream () in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. flooding (Open { stream = s; peer = mac.device.id }) in
      let hub, limited =
        List.fold_left
          (fun (hub, limited) _ ->
            let hub, actions = Cloud_server.Hub.hear hub ~now:0. (match extra mod 2 with 0 -> flooding | _ -> serving) (Frame { stream = s; data = String.make 1000 'x' }) in
            (hub, limited || List.exists (function Cloud_server.Hub.Send { message = Refused (Rate_limited _); _ } -> true | Send _ | Drop _ -> false) actions))
          (hub, false)
          (List.init (3 + (extra mod 5)) Fun.id)
      in
      expect "a guest's stream, either way, runs out of the guest's own bucket" limited;
      let _, announced = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = []; doors = [] }) in
      expect "and its host still announces: the revoke closes the guest"
        (not (List.exists (function Cloud_server.Hub.Send { message = Refused (Rate_limited _); _ } -> true | Send _ | Drop _ -> false) announced)
        && List.exists (function Cloud_server.Hub.Drop told -> link told = link flooding | Send _ -> false) announced);
      let hub, host = served [ door 0 ~expires:100. ] in
      let hub, waiting, _ = Option.get (Cloud_server.Hub.visit hub ~now:0. visit) in
      let away, _ = Cloud_server.Hub.leave hub host in
      let _, offline = Cloud_server.Hub.hear away ~now:0. waiting (Open { stream = stream (); peer = mac.device.id }) in
      expect "while its Mac is away a guest hears the Mac is offline, keeps its link, and its invite stands"
        (List.exists (function Cloud_server.Hub.Send { message = Refused (Peer_offline _); _ } -> true | Send _ | Drop _ -> false) offline
        && not (List.exists (function Cloud_server.Hub.Drop _ | Send { message = Refused Door_closed; _ } -> true | Send _ -> false) offline));
      match !failed with [] -> true | labels -> Test.fail_report (String.concat "; " (List.sort_uniq compare labels)))

let keys =
  Test.make ~name:"an invite's proof, door key and lock are three different things, none of them its digest, and each secret gives its own"
    ~count:(Pbt.count 300) Gen.(pair (string_size ~gen:char (return 32)) (string_size ~gen:char (return 32)))
    (fun (one, other) ->
      let digest secret = Digestif.SHA256.(to_hex (digest_string secret)) in
      let parts secret =
        let invite = Option.get (Cloud_seal.Invited.of_digest (digest secret)) in
        let key = Cloud_seal.Invited.key invite in
        [ Cloud_seal.Invited.proof invite; Door.Key.to_octets key; Door.Lock.to_octets (Cloud_seal.Invited.lock key) ]
      in
      let mine = parts one in
      List.length (List.sort_uniq compare mine) = 3
      && List.for_all (fun part -> part <> digest one && String.length part = 32) mine
      && (one = other || List.for_all (fun part -> not (List.mem part (parts other))) mine))

let digests =
  Test.make ~name:"an invite reads only from 64 lower-case hex digits" ~count:(Pbt.count 500) ~print:(Printf.sprintf "%S")
    Gen.(oneof [ Pbt.utf8; string_size ~gen:(oneof_list (List.of_seq (String.to_seq "0123456789abcdefABCDEF"))) (int_range 62 66) ])
    (fun text ->
      Option.is_some (Cloud_seal.Invited.of_digest text)
      = (String.length text = 64 && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) text))

let projects =
  Test.make ~name:"each project on the same device serves and revokes only its own door" ~count:(Pbt.count 30) Gen.(oneof_list [ (0, 1); (1, 0) ])
    (fun (first, second) ->
      let module Hub = Cloud_server.Hub in
      let hub, project = served [ door first ~expires:100. ] in
      let invite n = { Door.host = mac.device.id; door = List.nth ids n; key = key n } in
      let hub, guest, _ = Option.get (Hub.visit hub ~now:0. (invite first)) in
      let hub, other, _ = Hub.join hub mac in
      let hub, added = Hub.hear hub ~now:0. other (Serve { origin; candidates = []; doors = [ door second ~expires:100. ] }) in
      let hub, open_first = Hub.hear hub ~now:0. guest (Open { stream = stream (); peer = mac.device.id }) in
      let hub, next, _ = Option.get (Hub.visit hub ~now:0. (invite second)) in
      let hub, open_second = Hub.hear hub ~now:0. next (Open { stream = stream (); peer = mac.device.id }) in
      let hub, revoked = Hub.hear hub ~now:0. project (Serve { origin; candidates = []; doors = [] }) in
      let opens at = List.exists (function Hub.Send { link; message = Visited _ } -> link = at | Send _ | Drop _ -> false) in
      not (List.mem (Hub.Drop guest) added)
      && opens project open_first && opens other open_second
      && List.mem (Hub.Drop guest) revoked && not (List.mem (Hub.Drop next) revoked)
      && Option.is_none (Hub.visit hub ~now:0. (invite first)) && Option.is_some (Hub.visit hub ~now:0. (invite second)))

let () = Pbt.run [ gate; routed; bounded; keys; digests; projects ]
