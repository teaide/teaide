open QCheck2
open Cloud_wire

let octets size = Gen.string_size ~gen:Gen.char (Gen.return size)
let random = Gen.map (fun seed -> fun count -> String.sub (seed ^ seed ^ seed) 0 count) (octets 32)
let name = Gen.map (fun text -> Option.value (Name.of_string text) ~default:(Option.get (Name.of_string "Mac"))) Pbt.utf8
let device_id = Gen.map Device.Id.fresh random
let stream_id = Gen.map Stream.Id.fresh random
let sign = Gen.map (fun key -> Option.get (Public_key.Sign.of_octets key)) (octets 32)
let box = Gen.map (fun key -> Option.get (Public_key.Box.of_octets key)) (octets 32)
let kind = Gen.option (Gen.oneof_list Kind.[ Phone; Computer ])
let device = Gen.map2 (fun (id, name, sign, box) kind -> { Device.id; name; sign; box; kind }) (Gen.quad device_id name sign box) kind
let origin = Gen.map2 (fun host port -> Option.get (Origin.of_string (Printf.sprintf "http://%s:%d" host port))) (Gen.oneof_list [ "127.0.0.1"; "localhost"; "mac.local"; "10.0.0.7" ]) (Gen.int_range 1 65535)

let candidate =
  Gen.map3
    (fun reach host port -> Option.get (Candidate.make reach ~host:(Unix.inet_addr_of_string host) ~port))
    (Gen.oneof_list Candidate.[ Loopback; Lan; Public ])
    (Gen.oneof_list [ "127.0.0.1"; "192.168.1.20"; "::1"; "fe80::1" ])
    (Gen.int_range 1 65535)

let peer = Gen.map3 (fun device origin candidates -> { Peer.device; origin; candidates }) device origin (Gen.list_size (Gen.int_range 0 3) candidate)

let problem =
  Gen.oneof
    [
      Gen.oneof_list Problem.[ Local_off; Sign_in_unknown; Sign_in_expired; Unauthenticated; Device_unknown; Device_revoked; Challenge_unknown; Signature_invalid; Door_closed; Streams_full ];
      Gen.map (fun provider -> Problem.Provider_off provider) (Gen.oneof_list Provider.all);
      Gen.map (fun domain -> Problem.No_sso domain) Pbt.utf8;
      Gen.map (fun report -> Problem.Sign_in_failed report) Pbt.utf8;
      Gen.map (fun name -> Problem.Device_name_taken name) name;
      Gen.map (fun seconds -> Problem.Rate_limited { retry_after = float_of_int seconds /. 8. }) (Gen.int_range 0 10000);
      Gen.map (fun seconds -> Problem.Sign_ins_full { retry_after = float_of_int seconds /. 8. }) (Gen.int_range 0 10000);
      Gen.map (fun device -> Problem.Peer_offline device) device_id;
      Gen.map (fun stream -> Problem.Stream_unknown stream) stream_id;
      Gen.map (fun stream -> Problem.Stream_taken stream) stream_id;
      Gen.map2 (fun at expected -> Problem.Malformed { at; expected }) Pbt.utf8 Pbt.utf8;
    ]

let via = Gen.oneof [ Gen.map (fun provider -> Via.With provider) (Gen.oneof_list Provider.all); Gen.oneof_list Via.[ At_work; Local ] ]
let ascii = Gen.string_size ~gen:(Gen.char_range '!' '~') (Gen.int_range 1 40)
let subject = Gen.map (fun text -> Option.get (Identity.Subject.of_string text)) ascii

let identity =
  Gen.oneof
    [
      Gen.map (fun user -> Identity.Github { user }) (Gen.int_range 1 max_int);
      Gen.map (fun user -> Identity.Google user) subject;
      Gen.map2 (fun tenant user -> Identity.Microsoft { tenant; user }) subject subject;
      Gen.map (fun user -> Identity.Apple user) subject;
      Gen.map2 (fun issuer user -> Identity.Work { issuer; user }) subject subject;
      Gen.map (fun name -> Identity.Dev name) name;
    ]

let label = Gen.string_size ~gen:(Gen.oneof [ Gen.char_range 'a' 'z'; Gen.char_range '0' '9'; Gen.return '-' ]) (Gen.int_range 1 12)
let email =
  Gen.map3 (fun local first last -> Option.get (Email.of_string (String.map (function '@' -> '.' | c -> c) local ^ "@" ^ first ^ "." ^ last))) ascii label label

let way = Gen.oneof [ Gen.map (fun provider -> Pending.With provider) (Gen.oneof_list Provider.all); Gen.map (fun email -> Pending.At_work email) email ]
let answer = Gen.map3 (fun (name, id) random via -> { Sign_in.account = { Account.id; name }; session = Session.fresh_account random; via }) (Gen.pair name (Gen.map Account.Id.fresh random)) random via

let data = Gen.string_size ~gen:Gen.char (Gen.int_range 0 300)
let door_id = Gen.map (fun text -> Option.get (Door.Id.of_string text)) (Gen.string_size ~gen:(Gen.oneof_list (List.of_seq (String.to_seq "0123456789abcdef"))) (Gen.return 16))
let door = Gen.map3 (fun id lock seconds -> { Door.id; lock = Option.get (Door.Lock.of_octets lock); expires = float_of_int seconds /. 4. }) door_id (octets 32) (Gen.int_range 0 1_000_000)
let visit = Gen.map3 (fun host door key -> { Door.host; door; key = Option.get (Door.Key.of_octets key) }) device_id door_id (octets 32)

let up =
  Gen.oneof
    [
      Gen.map3 (fun origin candidates doors -> Link.Up.Serve { origin; candidates; doors }) origin (Gen.list_size (Gen.int_range 0 3) candidate) (Gen.list_size (Gen.int_range 0 3) door);
      Gen.map2 (fun stream peer -> Link.Up.Open { stream; peer }) stream_id device_id;
      Gen.map2 (fun stream data -> Link.Up.Frame { stream; data }) stream_id data;
      Gen.map (fun stream -> Link.Up.Close { stream }) stream_id;
    ]

let down =
  Gen.oneof
    [
      Gen.map (fun peers -> Link.Down.Presence peers) (Gen.list_size (Gen.int_range 0 3) peer);
      Gen.map2 (fun stream peer -> Link.Down.Opened { stream; peer }) stream_id device_id;
      Gen.map2 (fun stream data -> Link.Down.Frame { stream; data }) stream_id data;
      Gen.map (fun stream -> Link.Down.Closed { stream }) stream_id;
      Gen.map (fun problem -> Link.Down.Refused problem) problem;
      Gen.return Link.Down.Taken;
      Gen.map2 (fun stream door -> Link.Down.Visited { stream; door }) stream_id door_id;
    ]

let round_trip label gen to_json of_json =
  Test.make ~name:(label ^ " survives JSON text unchanged") ~count:(Pbt.count 300)
    ~print:(fun value -> Yojson.Safe.to_string (to_json value))
    gen
    (fun value ->
      Result.fold ~ok:(fun back -> Yojson.Safe.equal (to_json back) (to_json value)) ~error:(fun (`Cloud_wire _) -> false) (of_json (Yojson.Safe.from_string (Yojson.Safe.to_string (to_json value)))))

let sessions =
  Test.make ~name:"a session reads back from its bearer header as the same kind, never the other" ~count:(Pbt.count 300) random (fun random ->
      let account = Session.fresh_account random and device = Session.fresh_device random in
      match (Session.of_authorization (Session.authorization account), Session.of_authorization (Session.authorization device)) with
      | Some (Account back), Some (Device other) -> Session.secret back = Session.secret account && Session.secret other = Session.secret device
      | _ -> false)

let names =
  Test.make ~name:"a name parses only to 1..64 bytes of UTF-8 with no control characters, and parses to itself again" ~count:(Pbt.count 500) ~print:(Printf.sprintf "%S")
    Pbt.utf8 (fun text ->
      Option.fold ~none:true
        ~some:(fun parsed ->
          let shown = Name.to_string parsed in
          String.length shown >= 1 && String.length shown <= 64 && String.is_valid_utf_8 shown
          && String.for_all (fun c -> Char.code c >= 0x20 && c <> '\x7f') shown
          && Option.fold ~none:false ~some:(Name.equal parsed) (Name.of_string shown))
        (Name.of_string text))

let garbage =
  Test.make ~name:"any JSON either decodes or gives a typed error, never an exception" ~count:(Pbt.count 500) ~print:Yojson.Safe.to_string Pbt.json (fun json ->
      let settled = function Ok _ | Error (`Cloud_wire (_ : Decode.error)) -> true in
      settled (Link.Up.batch_of_json json) && settled (Link.Down.of_json json) && settled (Problem.of_json json) && settled (Peer.of_json json)
      && settled (Proof.of_json json) && settled (Sign_in.answer_of_json json)
      && settled (Pending.way_of_json json) && settled (Pending.started_of_json json) && settled (Pending.polled_of_json json) && settled (Pending.offer_of_json json))

let origins =
  let letter = Gen.char_range 'a' 'z' in
  let label = Gen.map2 (fun first rest -> String.make 1 first ^ rest) letter (Gen.string_size ~gen:(Gen.oneof [ letter; Gen.char_range '0' '9'; Gen.return '-' ]) (Gen.int_range 0 10)) in
  let octet = Gen.int_range 0 255 in
  let quad first second = Gen.map3 (fun a b (c, d) -> Printf.sprintf "%d.%d.%d.%d" a b c d) first second (Gen.pair octet octet) in
  let host =
    Gen.oneof
      [
        Gen.map (fun host -> (host, Origin.Loopback)) (Gen.oneof [ quad (Gen.return 127) octet; Gen.return "localhost"; Gen.map (fun name -> name ^ ".localhost") label ]);
        Gen.map
          (fun host -> (host, Origin.Local_network))
          (Gen.oneof
             [
               quad (Gen.return 10) octet;
               quad (Gen.return 192) (Gen.return 168);
               quad (Gen.return 172) (Gen.int_range 16 31);
               quad (Gen.return 100) (Gen.int_range 64 127);
               quad (Gen.return 169) (Gen.return 254);
               label;
               Gen.map2 ( ^ ) label (Gen.oneof_list [ ".local"; ".internal"; ".lan"; ".home.arpa"; ".orb.local" ]);
             ]);
        Gen.map
          (fun host -> (host, Origin.Internet))
          (Gen.oneof
             [
               quad (Gen.oneof_list [ 1; 8; 9; 11; 45; 99; 101; 126; 128; 168; 171; 173; 191; 193; 203; 223 ]) octet;
               quad (Gen.return 172) (Gen.oneof_list [ 0; 15; 32; 255 ]);
               quad (Gen.return 192) (Gen.oneof_list [ 0; 167; 169 ]);
               Gen.map3 (fun name domain top -> String.concat "." [ name; domain; top ]) label label (Gen.oneof_list [ "com"; "dev"; "io"; "net"; "invalid" ]);
             ]);
      ]
  in
  let shown = Gen.map3 (fun (host, place) port loud -> (host, place, port, match loud with true -> String.uppercase_ascii host | false -> host)) host (Gen.option (Gen.int_range 1 65535)) Gen.bool in
  let print (host, _, port, written) = Printf.sprintf "%s (%s) port %s" written host (Option.fold ~none:"none" ~some:string_of_int port) in
  let text scheme (_, _, port, written) = scheme ^ written ^ Option.fold ~none:"" ~some:(Printf.sprintf ":%d") port in
  let again origin = Option.fold ~none:false ~some:(fun back -> back = origin) (Origin.of_string (Origin.to_string origin)) in
  [
    Test.make ~name:"an https origin reads to its host in lower case, its port (443 when none) and where the host is, and prints as text that reads back the same"
      ~count:(Pbt.count 500) ~print shown (fun ((host, place, port, _) as shown) ->
        match Origin.of_string (text "https://" shown) with
        | Some (Secure secure as origin) -> secure.host = host && secure.port = Option.value port ~default:443 && secure.place = place && again origin
        | Some (Plain _) | None -> false);
    Test.make ~name:"plain http reads only for a host on this machine or the local network, and never for one on the internet" ~count:(Pbt.count 500) ~print shown
      (fun ((host, place, port, _) as shown) ->
        match (Origin.of_string (text "http://" shown), place) with
        | Some (Plain plain as origin), (Loopback | Local_network) -> plain.host = host && plain.port = Option.value port ~default:80 && again origin
        | None, Internet -> true
        | Some (Plain _ | Secure _), _ | None, (Loopback | Local_network) -> false);
    Test.make ~name:"an IPv4 address with an octet out of range, with a leading zero or with three parts never reads" ~count:(Pbt.count 300)
      ~print:(fun (scheme, host) -> scheme ^ host)
      (Gen.pair (Gen.oneof_list [ "http://"; "https://" ])
         (Gen.map3
            (fun a b written -> match written with `Wide -> Printf.sprintf "%d.%d.0.1" a (b + 256) | `Padded -> Printf.sprintf "%d.0%d.0.1" a b | `Short -> Printf.sprintf "%d.%d.1" a b)
            (Gen.oneof_list [ 1; 10; 127; 192 ]) octet
            (Gen.oneof_list [ `Wide; `Padded; `Short ])))
      (fun (scheme, host) -> Option.is_none (Origin.of_string (scheme ^ host)));
    Test.make ~name:"any text reads to nothing or to an origin that prints and reads back the same, and plain http never to a host on the internet" ~count:(Pbt.count 500)
      ~print:(Printf.sprintf "%S")
      (Gen.map2 ( ^ ) (Gen.oneof_list [ ""; "http://"; "https://"; "http://127.0.0.1"; "https://cloud.example.com" ]) Pbt.utf8)
      (fun text ->
        Option.fold ~none:true
          ~some:(fun origin ->
            again origin
            &&
            match origin with
            | Origin.Secure _ -> true
            | Plain _ -> (
                match Origin.of_string ("https://" ^ Origin.authority origin) with Some (Secure { place = Loopback | Local_network; _ }) -> true | Some (Secure { place = Internet; _ } | Plain _) | None -> false))
          (Origin.of_string text));
  ]

let () =
  Pbt.run
    ([
      round_trip "a device" device Device.to_json Device.of_json;
      round_trip "a peer" peer Peer.to_json Peer.of_json;
      round_trip "a door" door Door.to_json Door.of_json;
      Test.make ~name:"a guest's visit reads back from its subprotocol as itself, and only after ours" ~count:(Pbt.count 300) visit (fun visit ->
          let same (back : Door.visit) =
            Device.Id.equal back.host visit.host && String.equal (back.door :> string) (visit.door :> string) && Door.Key.to_octets back.key = Door.Key.to_octets visit.key
          in
          Option.fold ~none:false ~some:same (Link.visiting [ Link.chosen; Door.visit_to_string visit ])
          && Option.is_none (Link.visiting [ Door.visit_to_string visit ])
          && Option.is_none (Option.bind (Link.offered [ Link.chosen; Door.visit_to_string visit ]) Session.device_of_string));
      Test.make ~name:"a door's id is exactly 16 lower-case hex digits" ~count:(Pbt.count 500) ~print:(Printf.sprintf "%S")
        (Gen.oneof [ Pbt.utf8; Gen.string_size ~gen:(Gen.oneof_list (List.of_seq (String.to_seq "0123456789abcdefABCDEF."))) (Gen.int_range 14 18) ])
        (fun text ->
          match (Door.Id.of_string text, String.length text = 16 && String.for_all (String.contains "0123456789abcdef") text) with
          | Some id, true -> Door.Id.to_string id = text
          | None, false -> true
          | Some _, false | None, true -> false);
      round_trip "a problem" problem Problem.to_json Problem.of_json;
      round_trip "a batch of link messages up" (Gen.list_size (Gen.int_range 0 6) up) Link.Up.batch_to_json Link.Up.batch_of_json;
      round_trip "a link message down" down Link.Down.to_json Link.Down.of_json;
      round_trip "a sign-in" answer Sign_in.answer_to_json Sign_in.answer_of_json;
      round_trip "a way to sign in" way Pending.way_to_json Pending.way_of_json;
      round_trip "a way to sign in and where it goes back to" (Gen.pair way (Gen.oneof_list [ Pending.Core; App ])) Pending.started_way_to_json Pending.started_way_of_json;
      round_trip "a started sign-in"
        (Gen.map3 (fun code poll left -> { Pending.code = User_code.fresh code; page = "https://cloud.example.com/sign-in/in_00"; poll = Pending.Poll.fresh poll; left }) random random (Gen.int_range 0 900))
        Pending.started_to_json Pending.started_of_json;
      round_trip "a poll" (Gen.map Pending.Poll.fresh random) Pending.poll_to_json Pending.poll_of_json;
      round_trip "what a poll finds" (Gen.oneof [ Gen.return Pending.Waiting; Gen.map (fun answer -> Pending.Signed answer) answer ]) Pending.polled_to_json Pending.polled_of_json;
      round_trip "the ways a server offers"
        (Gen.map3
           (fun providers at_work local -> { Pending.providers = List.filter (fun provider -> List.mem provider providers) Provider.all; at_work; local })
           (Gen.list_size (Gen.int_range 0 4) (Gen.oneof_list Provider.all))
           (Gen.oneof_list Pending.[ Sso_offered; No_sso ])
           (Gen.oneof_list Pending.[ Local_offered; No_local ]))
        Pending.offer_to_json Pending.offer_of_json;
      Test.make ~name:"an identity reads back from the store's provider and subject as itself" ~count:(Pbt.count 300) identity (fun identity ->
          Option.fold ~none:false
            ~some:(fun back -> Identity.provider back = Identity.provider identity && Identity.subject back = Identity.subject identity && Identity.via back = Identity.via identity)
            (Identity.of_parts ~provider:(Identity.provider identity) ~subject:(Identity.subject identity)));
      Test.make ~name:"two different identities never share the store's key" ~count:(Pbt.count 300) (Gen.pair identity identity) (fun (one, other) ->
          (Identity.provider one, Identity.subject one) <> (Identity.provider other, Identity.subject other) || one = other);
      Test.make ~name:"a fresh code is XXXX-XXXX in Crockford's base32 and reads back as itself, in lower case, without its dash, and with I, L and O for 1, 1 and 0"
        ~count:(Pbt.count 500) ~print:(fun random -> User_code.to_string (User_code.fresh random)) random (fun random ->
          let code = User_code.fresh random in
          let shown = User_code.to_string code in
          let same text = Option.fold ~none:false ~some:(User_code.equal code) (User_code.of_string text) in
          String.length shown = 9 && shown.[4] = '-'
          && String.for_all (fun c -> c = '-' || String.contains "0123456789ABCDEFGHJKMNPQRSTVWXYZ" c) shown
          && same shown && same (String.lowercase_ascii shown)
          && same (String.concat "" (String.split_on_char '-' shown))
          && same (String.map (function '1' -> 'I' | '0' -> 'o' | c -> c) shown));
      Test.make ~name:"a code that is not 8 symbols of the alphabet never reads" ~count:(Pbt.count 500) ~print:(Printf.sprintf "%S") Pbt.utf8 (fun text ->
          Option.fold ~none:true ~some:(fun code -> String.length (String.concat "" (String.split_on_char '-' (String.trim text))) = 8 && String.length (User_code.to_string code) = 9) (User_code.of_string text));
      Test.make ~name:"an email reads only with one @ and a dotted domain, kept in lower case" ~count:(Pbt.count 300) ~print:Print.(option string)
        (Gen.map
           (fun (local, first, last) -> Option.map Email.to_string (Email.of_string (String.map (function '@' -> '.' | c -> c) local ^ "@" ^ first ^ "." ^ last)))
           (Gen.triple ascii label label))
        (fun shown ->
          Option.fold ~none:true
            ~some:(fun shown ->
              Option.fold ~none:false
                ~some:(fun email -> Email.to_string email = shown && (let domain = Domain.to_string (Email.domain email) in String.contains domain '.' && domain = String.lowercase_ascii domain))
                (Email.of_string shown))
            shown);
      round_trip "a proof"
        (Gen.map3 (fun device challenge signature -> { Proof.device; challenge = Challenge.fresh challenge; signature }) device_id random (octets 64))
        Proof.to_json Proof.of_json;
      round_trip "an enrolment" (Gen.map4 (fun name sign box kind -> { Enrol.name; sign; box; kind }) name sign box kind) Enrol.to_json Enrol.of_json;
      sessions;
      names;
      garbage;
    ]
    @ origins)
