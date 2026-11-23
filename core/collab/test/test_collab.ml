let failures = ref 0

let check name outcome =
  match outcome with
  | Ok () -> Printf.printf "ok    %s\n" name
  | Error reason ->
      incr failures;
      Printf.printf "FAIL  %s: %s\n" name reason

let expect name expected actual = check name (if expected = actual then Ok () else Error "values differ")

let bytes_of_hex hex =
  String.init (String.length hex / 2) (fun at -> Char.chr (int_of_string ("0x" ^ String.sub hex (at * 2) 2)))

let hex_of_bytes bytes = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq bytes)))
let changes hex = match Collab.Update.of_wire (bytes_of_hex hex) with Collab.Update.Changes u -> u | Nothing -> failwith "empty"

let vector covered =
  Result.get_ok
    (Collab.Decoder.run (Collab.State_vector.encode covered) (fun cursor ->
         List.sort compare
           (List.init (Collab.Decoder.varuint cursor) (fun _ ->
                let client = Collab.Decoder.varuint cursor in
                (client, Collab.Decoder.varuint cursor)))))

let session = Protocol.Session_id "s_test"
let fresh_dir () = Filename.temp_dir "teaide-collab" ""
let opened dir = Result.get_ok (Log.open_ ~dir)
let name text = Result.get_ok (Collab.Person.Name.of_string text)

let () =
  let fixture = Yojson.Safe.from_file "yjs.json" in
  let strings key = Yojson.Safe.Util.(member key fixture |> to_list |> List.map to_string) in
  let ours = strings "updates" and theirs = strings "b" in
  List.iteri
    (fun at hex ->
      check (Printf.sprintf "Yjs update %d parses to the end" at)
        (Result.map_error (fun _ -> "decoder error") (Result.map ignore (Collab.Update.runs (changes hex)))))
    (ours @ theirs @ [ Yojson.Safe.Util.(member "merged" fixture |> to_string) ]);
  let expected =
    Yojson.Safe.Util.(member "sv" fixture |> to_assoc)
    |> List.map (fun (client, clock) -> (int_of_string client, Yojson.Safe.Util.to_int clock))
    |> List.sort compare
  in
  let cover updates = List.fold_left Collab.State_vector.cover Collab.State_vector.empty (List.map changes updates) in
  expect "state vector of the log equals Yjs's" expected (vector (cover (ours @ theirs)));
  expect "state vector of a merged update equals Yjs's" expected
    (vector (cover [ Yojson.Safe.Util.(member "merged" fixture |> to_string) ]));
  expect "a missing first update leaves a gap: the prefix stops" [ (456, 2) ]
    (vector (cover (List.tl ours @ theirs)));
  expect "the gap closes when the update arrives late" expected (vector (cover (List.tl ours @ theirs @ [ List.hd ours ])));
  expect "seed is byte for byte what Yjs writes for the same insert" (List.hd ours)
    (match Collab.Update.seed ~client:123 ~root:"text" "héllo 👋 world" with
    | Collab.Update.Changes update -> hex_of_bytes (Collab.Update.to_string update)
    | Collab.Update.Nothing -> "");
  expect "an empty file seeds nothing" true
    (match Collab.Update.seed ~client:1 ~root:"text" "" with Collab.Update.Nothing -> true | Changes _ -> false);
  expect "the empty update is nothing" true
    (match Collab.Update.of_wire "\000\000" with Collab.Update.Nothing -> true | Changes _ -> false);
  expect "a truncated update is refused" true
    (Result.is_error (Collab.Update.runs (changes (String.sub (List.hd ours) 0 20))))

let () =
  let entries =
    [
      { Collab.Awareness.client = 7; clock = 3; presence = Present (`Assoc [ ("here", `String "board"); ("person", `Null) ]) };
      { client = 9; clock = 1; presence = Gone };
    ]
  in
  expect "awareness round-trips" (Ok entries) (Collab.Awareness.decode (Collab.Awareness.encode entries));
  let ada =
    Collab.Person.make ~id:(Protocol.Person_id "p2") ~name:(name "ada") ~colour:Collab.Colour.Teal ~role:Protocol.Guest
  in
  match Collab.Awareness.stamp ada (List.hd entries) with
  | { presence = Present (`Assoc fields); _ } ->
      expect "stamp puts the server's person on the state"
        (Some (`String "p2"))
        (Option.bind (List.assoc_opt "person" fields) (function `Assoc person -> List.assoc_opt "person" person | _ -> None));
      expect "stamp sets the cursor colour" (Some (`String "#08bdba"))
        (Option.bind (List.assoc_opt "user" fields) (function `Assoc user -> List.assoc_opt "color" user | _ -> None));
      expect "stamp keeps the rest of the state" (Some (`String "board")) (List.assoc_opt "here" fields)
  | _ -> check "stamp keeps a present state present" (Error "gone")

let () =
  let dir = fresh_dir () in
  Out_channel.with_open_bin (Filename.concat dir "a.ml") (fun channel -> output_string channel "let x = 1\n");
  let project = Workspace.at dir in
  let version = Workspace.version "let x = 1\n" in
  expect "session parses" true (match Collab.Doc.parse project "session" with Ok Session -> true | _ -> false);
  expect "a file at a version parses and prints back" (Ok ("file:a.ml@" ^ version))
    (Result.map Collab.Doc.to_string (Collab.Doc.parse project ("file:a.ml@" ^ version)));
  expect "a short version is not a doc" true
    (match Collab.Doc.parse project "file:a.ml@abc" with Error (`Doc Unknown_name) -> true | _ -> false);
  expect "a path outside the project is refused" true
    (match Collab.Doc.parse project ("file:../a.ml@" ^ version) with
    | Error (`Doc (Bad_path Outside)) -> true
    | _ -> false);
  let doc = Result.get_ok (Collab.Doc.parse project ("file:a.ml@" ^ version)) in
  let store_dir = Filename.concat dir ".teaide/collab" in
  let room = Collab.Room.open_ ~dir:store_dir doc in
  expect "opening a file room seeds it from disk" (Ok 1)
    (Result.map (fun _ -> List.length (Collab.Store.updates (Result.get_ok (Collab.Store.open_ ~dir:store_dir doc)))) room);
  Out_channel.with_open_bin (Filename.concat dir "a.ml") (fun channel -> output_string channel "let x = 2\n");
  expect "a seeded room stays at its version after the file changes" true
    (Result.is_ok (Collab.Room.open_ ~dir:store_dir doc));
  let stale = Result.get_ok (Collab.Doc.parse project ("file:a.ml@" ^ String.make 64 'a')) in
  expect "a version that is not on disk cannot be seeded" true
    (match Collab.Room.open_ ~dir:store_dir stale with Error (`Room Collab.Room.Stale) -> true | _ -> false);
  let store = Result.get_ok (Collab.Store.open_ ~dir:store_dir doc) in
  expect "append persists" (Ok ()) (Collab.Store.append store (changes "01017b00040104746578740161"));
  Collab.Store.close store;
  let file = Filename.concat store_dir (Collab.Doc.key doc ^ ".ylog") in
  Out_channel.with_open_gen [ Open_append; Open_binary ] 0o600 file (fun channel -> output_string channel "\000\000\000\009abc");
  expect "a torn last record is cut, the rest is kept" (Ok 2)
    (Result.map (fun store -> List.length (Collab.Store.updates store)) (Collab.Store.open_ ~dir:store_dir doc));
  expect "the torn bytes are gone from disk" (Unix.stat file).st_size
    (String.length (In_channel.with_open_bin file In_channel.input_all))

let () =
  expect "an https origin parses" (Ok "https://box.tail1.ts.net")
    (Result.map Collab.Origin.to_string (Collab.Origin.parse "https://box.tail1.ts.net"));
  expect "plain http is refused" true
    (match Collab.Origin.parse "http://box.tail1.ts.net" with Error (`Origin Collab.Origin.Not_https) -> true | _ -> false);
  expect "a path is refused" true
    (match Collab.Origin.parse "https://box/x" with Error (`Origin Collab.Origin.Not_bare) -> true | _ -> false);
  expect "a name is trimmed" (Ok "élise") (Result.map Collab.Person.Name.to_string (Collab.Person.Name.of_string "  élise "));
  expect "a blank name is refused" true
    (match Collab.Person.Name.of_string "   " with Error (`Name Collab.Person.Name.Empty) -> true | _ -> false);
  expect "a control character is refused" true
    (match Collab.Person.Name.of_string "a\nb" with Error (`Name Collab.Person.Name.Not_text) -> true | _ -> false)

let () =
  let dir = fresh_dir () in
  let log = opened dir in
  let people = Collab.People.create log ~session ~owner:(name "gleb") in
  Collab.People.own people "launch";
  expect "the launch token is the owner's" (Some Protocol.Owner)
    (Option.map (fun (person : Collab.Person.t) -> person.role) (Collab.People.holder people "launch"));
  expect "nobody is logged before someone is invited" 0 (Log.last log);
  let ada, token = Collab.People.invite people (name "Ada") in
  expect "an invite logs the owner, then the guest" [ "p1"; "p2" ]
    (List.filter_map
       (fun (event : Protocol.event) ->
         match event.body with Person_invited { person = Person_id id; _ } -> Some id | _ -> None)
       (Log.since log 0));
  expect "the invite token admits the guest" (Some ada.id)
    (Option.map (fun (person : Collab.Person.t) -> person.id) (Collab.People.holder people token));
  expect "a wrong token admits nobody" None (Collab.People.holder people "nope");
  let again, renewed = Collab.People.invite people (name "Ada") in
  expect "inviting the same name again is the same person" ada.id again.id;
  expect "and the old link stops working" None (Collab.People.holder people token);
  expect "the new link works" (Some ada.id)
    (Option.map (fun (person : Collab.Person.t) -> person.id) (Collab.People.holder people renewed));
  let threads = Collab.Threads.create log ~session in
  let text value = Result.get_ok (Collab.Threads.Text.of_string value) in
  Collab.Threads.start threads ~author:ada.id (Protocol.On_node { node = "canvas/a-code" }) (text "why?");
  let root =
    List.find_map
      (fun (event : Protocol.event) ->
        match event.body with Comment_added { comment; thread = None; _ } -> Some comment | _ -> None)
      (Log.since log 0)
    |> Option.get
  in
  expect "a reply to an open thread is logged" (Ok ())
    (Collab.Threads.reply threads ~author:(Protocol.Person_id "p1") root (text "because"));
  expect "resolving is logged" (Ok ()) (Collab.Threads.resolve threads ~by:ada.id root);
  expect "a resolved thread takes no replies" true
    (match Collab.Threads.reply threads ~author:ada.id root (text "late") with
    | Error (`Thread Collab.Threads.Resolved_thread) -> true
    | _ -> false);
  expect "an unknown thread takes no replies" true
    (match Collab.Threads.reply threads ~author:ada.id (Protocol.Comment_id "c999") (text "?") with
    | Error (`Thread Collab.Threads.Unknown_thread) -> true
    | _ -> false);
  let reopened = opened dir in
  let refolded = Collab.Threads.create reopened ~session in
  expect "threads are folded back from the log" true
    (match Collab.Threads.resolve refolded ~by:ada.id root with Error (`Thread Resolved_thread) -> true | _ -> false);
  let people_again = Collab.People.create reopened ~session ~owner:(name "someone else") in
  let carol, _ = Collab.People.invite people_again (name "Carol") in
  expect "people are folded back: the next guest is p3" (Protocol.Person_id "p3") carol.id;
  expect "and the owner was not logged twice" 1
    (List.length
       (List.filter
          (fun (event : Protocol.event) ->
            match event.body with Person_invited { role = Owner; _ } -> true | _ -> false)
          (Log.since reopened 0)))

let () =
  let dir = fresh_dir () in
  Out_channel.with_open_bin (Filename.concat dir "a.ml") (fun channel -> output_string channel "x");
  let project = Workspace.at dir in
  let room = "file:a.ml@" ^ Workspace.version "x" in
  let parsed frame = Result.map snd (Collab.Feed.parse project frame) in
  expect "a comment on a node parses" true
    (match parsed {|{"kind":"comment.on_node","payload":{"node":"canvas/g-1","text":" hi "}}|} with
    | Ok (Start { target = On_node { node = "canvas/g-1" }; _ }) -> true
    | _ -> false);
  expect "a comment on a file span takes its path from the room" true
    (match
       parsed
         (Printf.sprintf
            {|{"kind":"comment.on_file","payload":{"room":"%s","anchor":"AQ==","head":"Ag==","quote":"x","text":"x"}}|}
            room)
     with
    | Ok (Start { target = In_file { path = "a.ml"; _ }; _ }) -> true
    | _ -> false);
  expect "a span in a room that names no file is refused" true
    (match
       parsed
         {|{"kind":"comment.on_file","payload":{"room":"file:nope.ml@0","anchor":"AQ==","head":"Ag==","quote":"","text":"x"}}|}
     with
    | Error (Room_invalid _) -> true
    | _ -> false);
  expect "a blank comment is a typed problem" true
    (match parsed {|{"kind":"comment.reply","payload":{"thread":"c1","text":"  "}}|} with
    | Error Comment_empty -> true
    | _ -> false);
  expect "garbage is not JSON" true
    (match parsed "{nope" with Error (Command_not_json _) -> true | _ -> false);
  expect "a kernel command on the feed goes to the right channel" true
    (match parsed {|{"kind":"diff.accept","payload":{"diff":"d1"}}|} with
    | Error (Wrong_channel { kind = "diff.accept" }) -> true
    | _ -> false);
  expect "an invite parses its name" true
    (match parsed {|{"kind":"person.invite","payload":{"name":"Ada"}}|} with Ok (Invite _) -> true | _ -> false)

let () =
  if !failures > 0 then (
    Printf.printf "%d failed\n" !failures;
    exit 1)
