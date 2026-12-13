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
      Gen.oneof_list Problem.[ One_account_only; Unauthenticated; Device_unknown; Device_revoked; Challenge_unknown; Signature_invalid ];
      Gen.map (fun name -> Problem.Device_name_taken name) name;
      Gen.map (fun seconds -> Problem.Rate_limited { retry_after = float_of_int seconds /. 8. }) (Gen.int_range 0 10000);
      Gen.map (fun device -> Problem.Peer_offline device) device_id;
      Gen.map (fun stream -> Problem.Stream_unknown stream) stream_id;
      Gen.map (fun stream -> Problem.Stream_taken stream) stream_id;
      Gen.map2 (fun at expected -> Problem.Malformed { at; expected }) Pbt.utf8 Pbt.utf8;
    ]

let data = Gen.string_size ~gen:Gen.char (Gen.int_range 0 300)

let up =
  Gen.oneof
    [
      Gen.map2 (fun origin candidates -> Link.Up.Serve { origin; candidates }) origin (Gen.list_size (Gen.int_range 0 3) candidate);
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
      && settled (Proof.of_json json) && settled (Sign_in.answer_of_json json))

let () =
  Pbt.run
    [
      round_trip "a device" device Device.to_json Device.of_json;
      round_trip "a peer" peer Peer.to_json Peer.of_json;
      round_trip "a problem" problem Problem.to_json Problem.of_json;
      round_trip "a batch of link messages up" (Gen.list_size (Gen.int_range 0 6) up) Link.Up.batch_to_json Link.Up.batch_of_json;
      round_trip "a link message down" down Link.Down.to_json Link.Down.of_json;
      round_trip "a sign-in"
        (Gen.map3 (fun name id random -> { Sign_in.account = { Account.id; name }; session = Session.fresh_account random }) name (Gen.map Account.Id.fresh random) random)
        Sign_in.answer_to_json Sign_in.answer_of_json;
      round_trip "a proof"
        (Gen.map3 (fun device challenge signature -> { Proof.device; challenge = Challenge.fresh challenge; signature }) device_id random (octets 64))
        Proof.to_json Proof.of_json;
      round_trip "an enrolment" (Gen.map4 (fun name sign box kind -> { Enrol.name; sign; box; kind }) name sign box kind) Enrol.to_json Enrol.of_json;
      sessions;
      names;
      garbage;
    ]
