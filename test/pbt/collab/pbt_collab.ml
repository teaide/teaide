open QCheck2

(** One struct of a Yjs update, as the tests write it. *)
type structure =
  | Gc of int  (** Garbage collected clocks: they count as held. *)
  | Skip of int  (** Clocks the update does not carry: a gap. *)
  | Text of string  (** A string inserted at the root, one clock per UTF-16 unit. *)

(** One client's section of an update. *)
type section = { client : int; clock : int; structs : structure list }

(** What a test does to a set of comment threads. *)
type act = Start | Reply of int | Reply_to_reply of int | Resolve of int

let session = Protocol.Session_id "s_pbt"
let name text = Result.get_ok (Collab.Person.Name.of_string text)
let fresh () = Filename.temp_dir "teaide-pbt-collab" ""
let opened dir = Result.get_ok (Log.open_ ~dir)

let unit_test name check = Test.make ~name ~count:1 Gen.unit (fun () -> check ())

let update sections deletions =
  let out = Collab.Encoder.create () in
  Collab.Encoder.varuint out (List.length sections);
  List.iter
    (fun { client; clock; structs } ->
      Collab.Encoder.varuint out (List.length structs);
      Collab.Encoder.varuint out client;
      Collab.Encoder.varuint out clock;
      List.iter
        (function
          | Gc length ->
              Collab.Encoder.uint8 out 0;
              Collab.Encoder.varuint out length
          | Skip length ->
              Collab.Encoder.uint8 out 10;
              Collab.Encoder.varuint out length
          | Text text ->
              Collab.Encoder.uint8 out 4;
              Collab.Encoder.varuint out 1;
              Collab.Encoder.var_bytes out "text";
              Collab.Encoder.var_bytes out text)
        structs)
    sections;
  Collab.Encoder.varuint out (List.length deletions);
  List.iter
    (fun (client, ranges) ->
      Collab.Encoder.varuint out client;
      Collab.Encoder.varuint out (List.length ranges);
      List.iter
        (fun (clock, length) ->
          Collab.Encoder.varuint out clock;
          Collab.Encoder.varuint out length)
        ranges)
    deletions;
  Collab.Encoder.contents out

let changes bytes = match Collab.Update.of_wire bytes with Changes update -> update | Nothing -> Test.fail_report "an update read as empty"

let section =
  Gen.(
    map3
      (fun client clock structs -> { client; clock; structs })
      (oneof [ int_range 0 4; int_range 0 ((1 lsl 32) - 1) ])
      (int_range 0 50)
      (list_size (int_range 1 5)
         (oneof
            [
              map (fun length -> Gc length) (int_range 1 6);
              map (fun length -> Skip length) (int_range 1 6);
              map (fun text -> Text text) (map (String.concat "") (list_size (int_range 1 4) (oneof_list [ "a"; "é"; "中"; "😀"; "𝄞"; "\u{FEFF}" ])));
            ])))

let print_section { client; clock; structs } =
  Printf.sprintf "client %d at %d: %s" client clock
    (String.concat " "
       (List.map (function Gc length -> Printf.sprintf "gc %d" length | Skip length -> Printf.sprintf "skip %d" length | Text text -> Printf.sprintf "%S" text) structs))

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"lib0: every number and byte string the relay accepts reads back as it was written, in order" ~count
        ~print:Print.(list (pair int string))
        Gen.(list_size (int_range 0 8) (pair (oneof [ int_range 0 127; int_range 128 16383; int_range 0 ((1 lsl 56) - 1) ]) Pbt.utf8))
        (fun written ->
          let out = Collab.Encoder.create () in
          List.iter
            (fun (number, bytes) ->
              Collab.Encoder.varuint out number;
              Collab.Encoder.var_bytes out bytes)
            written;
          Collab.Decoder.run (Collab.Encoder.contents out) (fun cursor ->
              List.map
                (fun _ ->
                  let number = Collab.Decoder.varuint cursor in
                  (number, Collab.Decoder.var_bytes cursor))
                written)
          = Ok written);
      Test.make ~name:"lib0: a number too wide for the relay is refused as oversized, never misread" ~count
        ~print:Print.int
        Gen.(int_range (1 lsl 56) max_int)
        (fun number ->
          let out = Collab.Encoder.create () in
          Collab.Encoder.varuint out number;
          match Collab.Decoder.run (Collab.Encoder.contents out) Collab.Decoder.varuint with Error (`Decoder Oversized) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"updates: the relay reads the clocks each client's structs cover, a skip splitting a run and a string counting its UTF-16 units"
        ~count ~print:Print.(pair (list print_section) (fun _ -> "deletions"))
        Gen.(pair (list_size (int_range 0 4) section) (list_size (int_range 0 2) (pair (int_range 0 9) (list_size (int_range 0 3) (pair (int_range 0 99) (int_range 1 9))))))
        (fun (sections, deleted) ->
          let utf16 text =
            let rec units at count =
              if at >= String.length text then count
              else
                let decoded = String.get_utf_8_uchar text at in
                units (at + Uchar.utf_decode_length decoded) (count + (Uchar.utf_16_byte_length (Uchar.utf_decode_uchar decoded) / 2))
            in
            units 0 0
          in
          let expected =
            List.concat_map
              (fun { client; clock; structs } ->
                let closed first after runs = if after > first then { Collab.Update.client; first; after } :: runs else runs in
                let first, after, runs =
                  List.fold_left
                    (fun (first, at, runs) structure ->
                      match structure with
                      | Gc length -> (first, at + length, runs)
                      | Text text -> (first, at + utf16 text, runs)
                      | Skip length -> (at + length, at + length, closed first at runs))
                    (clock, clock, []) structs
                in
                List.rev (closed first after runs))
              sections
          in
          match Collab.Update.of_wire (update sections deleted) with Changes changed -> Collab.Update.runs changed = Ok expected | Nothing -> expected = []);
      Test.make ~name:"updates: a cut-short update is refused as truncated, and one with bytes after its end as leftover" ~count
        ~print:Print.(pair (list print_section) int)
        Gen.(pair (list_size (int_range 1 3) section) nat)
        (fun (sections, cut) ->
          let whole = update sections [] in
          let short = String.sub whole 0 (cut mod String.length whole) in
          (match Collab.Update.runs (changes short) with Error (`Decoder Truncated) -> true | Ok _ | Error _ -> false)
          && match Collab.Update.runs (changes (whole ^ "\001")) with Error (`Decoder (Leftover 1)) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"state vector: each client's clock is the first one no update has reached, whatever order the updates came in" ~count
        ~print:Print.(list (triple int int int))
        Gen.(list_size (int_range 0 12) (triple (int_range 0 3) (int_range 0 20) (int_range 1 5)))
        (fun runs ->
          let vector covered =
            Result.get_ok
              (Collab.Decoder.run (Collab.State_vector.encode covered) (fun cursor ->
                   List.init (Collab.Decoder.varuint cursor) (fun _ ->
                       let client = Collab.Decoder.varuint cursor in
                       (client, Collab.Decoder.varuint cursor))))
          in
          let covered runs =
            List.fold_left
              (fun covered (client, first, length) -> Collab.State_vector.cover covered (changes (update [ { client; clock = first; structs = [ Gc length ] } ] [])))
              Collab.State_vector.empty runs
          in
          let reached client clock = List.exists (fun (owner, first, length) -> owner = client && first <= clock && clock < first + length) runs in
          let expected =
            List.filter_map
              (fun client ->
                let rec first clock = if reached client clock then first (clock + 1) else clock in
                match first 0 with 0 -> None | clock -> Some (client, clock))
              [ 0; 1; 2; 3 ]
          in
          List.sort compare (vector (covered runs)) = expected && List.sort compare (vector (covered (List.rev runs))) = expected);
      Test.make ~name:"awareness: every client's clock and state read back as they were sent" ~count
        ~print:(fun entries -> string_of_int (List.length entries))
        Gen.(
          list_size (int_range 0 6)
            (map3
               (fun client clock presence -> { Collab.Awareness.client; clock; presence })
               (int_range 0 ((1 lsl 53) - 1))
               (int_range 0 ((1 lsl 32) - 1))
               (oneof [ pure Collab.Awareness.Gone; map (fun json -> Collab.Awareness.Present (`List [ json ])) Pbt.json ])))
        (fun entries -> Collab.Awareness.decode (Collab.Awareness.encode entries) = Ok entries);
      Test.make ~name:"awareness: whoever a client claims to be, others see the relay's person and colour once, and the rest of its state as it was"
        ~count
        ~print:(fun (fields, n) -> Printf.sprintf "%s as p%d" (Yojson.Safe.to_string (`Assoc fields)) n)
        Gen.(
          pair
            (list_size (int_range 0 5) (pair (oneof_list [ "person"; "user"; "here"; "cursor"; "selection" ]) (oneof [ map (fun text -> `String text) Pbt.utf8; pure (`Assoc [ ("person", `String "p0") ]) ])))
            (int_range 1 9))
        (fun (fields, n) ->
          let someone =
            Collab.Person.make ~id:(Protocol.Person_id (Printf.sprintf "p%d" n)) ~name:(name (Printf.sprintf "Person %d" n)) ~colour:(Collab.Colour.nth n) ~role:Protocol.Guest
          in
          match Collab.Awareness.stamp someone { client = 1; clock = 1; presence = Present (`Assoc fields) } with
          | { presence = Present (`Assoc stamped); _ } ->
              let claimed key = List.filter_map (fun (named, value) -> if String.equal named key then Some value else None) stamped in
              let colour =
                List.concat_map (function `Assoc user -> List.filter_map (fun (key, value) -> if String.equal key "color" then Some value else None) user | _ -> []) (claimed "user")
              in
              claimed "person" = [ Collab.Person.to_json someone ]
              && colour = [ `String (Collab.Colour.hex someone.colour) ]
              && List.filter (fun (key, _) -> not (List.mem key [ "person"; "user" ])) stamped = List.filter (fun (key, _) -> not (List.mem key [ "person"; "user" ])) fields
          | { presence = Present _ | Gone; _ } -> false);
      Test.make ~name:"names: a name of 1 to 40 printable characters is kept as written, its surrounding blanks trimmed; a longer one is refused" ~count
        ~print:Print.(triple string (list string) string)
        Gen.(
          let blank = map (String.concat "") (list_size (int_range 0 3) (oneof_list [ " "; "\t"; "\n"; "\r" ])) in
          let letter = oneof_list [ "a"; "Z"; "é"; "ж"; "中"; "😀"; "𝄞"; "-"; "'" ] in
          triple blank (map2 List.cons letter (list_size (int_range 0 49) (oneof [ letter; map2 ( ^ ) (oneof_list [ " "; "  " ]) letter ]))) blank)
        (fun (before, letters, after) ->
          let core = String.concat "" letters in
          let characters = String.fold_left (fun count c -> if Char.code c land 0xC0 = 0x80 then count else count + 1) 0 core in
          match (Collab.Person.Name.of_string (before ^ core ^ after), characters <= 40) with
          | Ok kept, true -> String.equal (Collab.Person.Name.to_string kept) core
          | Error (`Name Collab.Person.Name.Too_long), false -> true
          | (Ok _ | Error _), _ -> false);
      Test.make ~name:"names: a control character or a byte that is not UTF-8 inside a name refuses it" ~count
        ~print:Print.(triple string string string)
        Gen.(triple (oneof_list [ "a"; "Ada"; "é" ]) (oneof_list [ "\001"; "\x1b"; "\x7f"; "\u{85}"; "\u{9F}"; "\n"; "\t"; "\xff"; "\xc3"; "\xed\xa0\x80" ]) (oneof_list [ "b"; "Lovelace"; "中" ]))
        (fun (before, bad, after) ->
          match Collab.Person.Name.of_string (before ^ bad ^ after) with Error (`Name Collab.Person.Name.Not_text) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"origins: an https host is accepted lowercased, as a browser sends it back, and anything after the host refuses it" ~count
        ~print:Print.(triple string string string)
        Gen.(
          triple
            (oneof_list [ "https://"; "HTTPS://"; "Https://" ])
            (map (String.concat ".") (list_size (int_range 1 3) (string_size ~gen:(oneof_list [ 'a'; 'B'; 'x'; '0'; '-' ]) (int_range 1 6))))
            (oneof_list [ ""; ":8443"; "/"; "/path"; "?q=1"; "#top"; "@evil"; " x" ]))
        (fun (scheme, host, rest) ->
          let sent = "https://" ^ String.lowercase_ascii host ^ rest in
          match (Collab.Origin.parse (scheme ^ host ^ rest), String.exists (fun c -> String.contains "/?#@ " c) rest) with
          | Ok origin, false -> String.equal (Collab.Origin.to_string origin) sent && Option.is_some (Collab.Origin.matches origin sent)
          | Error (`Origin Collab.Origin.Not_bare), true -> true
          | (Ok _ | Error _), _ -> false);
      Test.make ~name:"origins: anything but https is refused, so a token never crosses in clear text" ~count ~print:Print.string
        Gen.(map2 ( ^ ) (oneof_list [ "http://"; "ws://"; "wss://"; "file://"; "https:/"; "https:"; ""; "javascript:" ]) (oneof_list [ "box.ts.net"; "localhost"; "" ]))
        (fun text -> match Collab.Origin.parse text with Error (`Origin Collab.Origin.Not_https) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"colours: eight people who join one after another all get different colours, and each colour reads back by its name" ~count
        ~print:Print.int Gen.(int_range 0 10_000)
        (fun first ->
          let colours = List.init 8 (fun at -> Collab.Colour.nth (first + at)) in
          List.length (List.sort_uniq compare colours) = 8
          && List.for_all (fun colour -> Collab.Colour.of_string (Collab.Colour.to_string colour) = Some colour) colours
          && List.length (List.sort_uniq String.compare (List.map Collab.Colour.hex colours)) = 8);
      Test.make ~name:"threads: a reply lands only on a thread that was started and not resolved, and the log read back agrees" ~count:(Pbt.count 100)
        ~print:
          Print.(
            list (function Start -> "start" | Reply n -> Printf.sprintf "reply %d" n | Reply_to_reply n -> Printf.sprintf "reply to reply %d" n | Resolve n -> Printf.sprintf "resolve %d" n))
        Gen.(
          list_size (int_range 0 20)
            (oneof_weighted
               [ (2, pure Start); (3, map (fun n -> Reply n) (int_range 0 4)); (1, map (fun n -> Reply_to_reply n) (int_range 0 4)); (2, map (fun n -> Resolve n) (int_range 0 4)) ]))
        (fun acts ->
          let dir = fresh () in
          let log = opened dir in
          let threads = Collab.Threads.create log ~session in
          let text = Result.get_ok (Collab.Threads.Text.of_string "look") in
          let author = Protocol.Person_id "p1" in
          let newest () =
            List.find_map
              (fun (event : Protocol.event) -> match event.body with Comment_added { comment; _ } -> Some comment | _ -> None)
              (List.rev (Log.since log 0))
          in
          let expected standing = function
            | `Open -> Result.is_ok standing
            | `Resolved -> ( match standing with Error (`Thread Collab.Threads.Resolved_thread) -> true | Ok () | Error _ -> false)
            | `Unknown -> ( match standing with Error (`Thread Collab.Threads.Unknown_thread) -> true | Ok () | Error _ -> false)
          in
          let state model id = Option.value ~default:`Unknown (List.assoc_opt id model) in
          let model, _, held =
            List.fold_left
              (fun (model, replies, held) act ->
                let picked n = List.nth_opt (List.rev_map fst model) n in
                let unknown = Protocol.Comment_id "c999" in
                match act with
                | Start ->
                    Collab.Threads.start threads ~author (On_node { node = "canvas/a" }) text;
                    (model @ [ (Option.get (newest ()), `Open) ], replies, held)
                | Reply n ->
                    let id = Option.value ~default:unknown (picked n) in
                    let outcome = Collab.Threads.reply threads ~author id text in
                    let replies = Option.fold ~none:replies ~some:(fun reply -> if Result.is_ok outcome then reply :: replies else replies) (newest ()) in
                    (model, replies, held && expected outcome (state model id))
                | Reply_to_reply n ->
                    let id = Option.value ~default:unknown (List.nth_opt replies n) in
                    (model, replies, held && expected (Collab.Threads.reply threads ~author id text) `Unknown)
                | Resolve n ->
                    let id = Option.value ~default:unknown (picked n) in
                    let outcome = Collab.Threads.resolve threads ~by:author id in
                    (List.map (fun (known, standing) -> (known, if known = id then `Resolved else standing)) model, replies, held && expected outcome (state model id)))
              ([], [], true) acts
          in
          let refolded = Collab.Threads.create (opened dir) ~session in
          held && List.for_all (fun (id, standing) -> expected (Collab.Threads.reply refolded ~author id text) standing) model);
      Test.make ~name:"people: inviting a name again is the same person, only their newest link admits them, and the log keeps who is who" ~count:(Pbt.count 100)
        ~print:Print.(list string)
        Gen.(list_size (int_range 1 10) (oneof_list [ "Ada"; "Grace"; "Edsger"; "ada" ]))
        (fun names ->
          let log = opened (fresh ()) in
          let people = Collab.People.create log ~session ~owner:(name "Gleb") in
          let invited = List.map (fun guest -> (guest, Collab.People.invite people (name guest))) names in
          let id (person : Collab.Person.t) = person.id in
          let holder token = Option.map id (Collab.People.holder people token) in
          let newest guest = List.find_map (fun (named, (_, token)) -> if String.equal named guest then Some token else None) (List.rev invited) in
          let refolded = Collab.People.create log ~session ~owner:(name "Someone else") in
          List.for_all
            (fun (guest, ((person : Collab.Person.t), token)) ->
              let same = List.for_all (fun (named, (other, _)) -> String.equal named guest = (id other = person.id)) invited in
              let admits = holder token = if newest guest = Some token then Some person.id else None in
              same && admits && id (Collab.People.welcome refolded (name guest)) = person.id && person.role = Protocol.Guest)
            invited
          && (Collab.People.owner refolded).id = (Collab.People.owner people).id);
      unit_test "awareness: a state that is not JSON reads as gone" (fun () ->
          let out = Collab.Encoder.create () in
          List.iter (Collab.Encoder.varuint out) [ 1; 7; 3 ];
          Collab.Encoder.var_bytes out "{nope";
          Collab.Awareness.decode (Collab.Encoder.contents out) = Ok [ { client = 7; clock = 3; presence = Gone } ]);
      unit_test "comments: a blank comment is refused, one of 16 KB is kept, one byte more is refused" (fun () ->
          (match Collab.Threads.Text.of_string " \n\t " with Error (`Text Collab.Threads.Text.Empty) -> true | Ok _ | Error _ -> false)
          && Result.is_ok (Collab.Threads.Text.of_string ("  " ^ String.make 16_384 'a' ^ "\n"))
          && match Collab.Threads.Text.of_string (String.make 16_385 'a') with Error (`Text Collab.Threads.Text.Too_long) -> true | Ok _ | Error _ -> false);
      unit_test "origins: a bare scheme has no host" (fun () ->
          match Collab.Origin.parse "https://" with Error (`Origin Collab.Origin.No_host) -> true | Ok _ | Error _ -> false);
      unit_test "updates: a struct of a kind Yjs does not write is refused by its tag" (fun () ->
          let out = Collab.Encoder.create () in
          List.iter (Collab.Encoder.varuint out) [ 1; 1; 5; 0 ];
          Collab.Encoder.uint8 out 0x9f;
          List.iter (Collab.Encoder.varuint out) [ 5; 0 ];
          match Collab.Update.runs (changes (Collab.Encoder.contents out)) with Error (`Decoder (Unknown_tag 31)) -> true | Ok _ | Error _ -> false);
      unit_test "names: the 41st character is one too many; an empty name is refused" (fun () ->
          Result.is_ok (Collab.Person.Name.of_string (String.concat "" (List.init 40 (Fun.const "😀"))))
          && (match Collab.Person.Name.of_string (String.concat "" (List.init 41 (Fun.const "é"))) with Error (`Name Collab.Person.Name.Too_long) -> true | Ok _ | Error _ -> false)
          && match Collab.Person.Name.of_string "" with Error (`Name Collab.Person.Name.Empty) -> true | Ok _ | Error _ -> false);
    ]
