open QCheck2

let ulid time entropy = Chat.Ulid.make ~time ~entropy
let conversations = [| ulid 1_700_000_000_000 "conversaA0"; ulid 1_700_000_000_000 "conversaB0"; ulid 1_700_000_000_000 "conversaC0" |]
let people = [| ("01JD000000000000000000000A:p1", "Ada", "purple"); ("01JD000000000000000000000B:p1", "Bo", "teal"); ("01JD000000000000000000000C:p2", "Cy", "cyan") |]

let person machine =
  let key, name, colour = people.(machine) in
  Chat.Author.person ~key ~name ~colour

(** What one machine does to a conversation in a simulated run. *)
type step =
  | Say of string
  | Answer of string
  | Title of string
  | Pinning of Chat.Event.pin
  | Shelving of Chat.Event.shelf
  | Showing of Chat.Event.visibility
  | Delete
  | Hide
  | Place of string * string option
  | Link of string * string option

let worktree = Gen.oneof_list [ "."; ".teaide/worktrees/g1"; ".teaide/worktrees/g1-a2"; "../beside" ]
let branch = Gen.oneof_list [ None; Some "main"; Some "teaide/g1"; Some "teaide/g1-a2" ]
let located worktree branch = match Chat.Event.place ~worktree ~branch with Ok place -> place | Error (`Event _) -> Test.fail_reportf "the place %S did not parse" worktree

let step =
  Gen.(
    oneof_weighted
      [
        (5, map (fun text -> Say text) Pbt.utf8);
        (3, map (fun text -> Answer text) Pbt.utf8);
        (2, map (fun text -> Title text) Pbt.utf8);
        (1, map (fun pin -> Pinning pin) (oneof_list [ Chat.Event.Pinned; Unpinned ]));
        (1, map (fun shelf -> Shelving shelf) (oneof_list [ Chat.Event.Active; Archived ]));
        (1, map (fun shown -> Showing shown) (oneof_list [ Chat.Event.Private; Shared ]));
        (1, pure Delete);
        (1, pure Hide);
        (1, map2 (fun worktree branch -> Place (worktree, branch)) worktree branch);
        (1, map2 (fun worktree branch -> Link (worktree, branch)) worktree branch);
      ])

let run =
  Gen.(
    list_size (int_range 1 40)
      (tup5 (int_range 0 2) (int_range 0 2) (int_range 1_700_000_000_000 1_700_000_000_400) (string_size (pure 10)) step))

let simulated script =
  let clocks = Array.make 3 Chat.Stamp.zero in
  let said = Array.make 3 None in
  List.map
    (fun (machine, which, wall, entropy, step) ->
      let stamp = Chat.Stamp.next clocks.(machine) ~now:wall in
      clocks.(machine) <- stamp;
      let id = ulid wall entropy in
      let turn turn = Chat.Event.Turn { turn; quoted = None } in
      let change : Chat.Event.change =
        match (step, said.(which)) with
        | Say text, _ | Answer text, None ->
            said.(which) <- Some id;
            turn (Said { text; context = [] })
        | Answer text, Some reply_to -> turn (Answered { reply_to; text; sources = [ { path = "a.ml"; line = Some 3 } ]; tokens = 7 })
        | Title title, _ -> Titled title
        | Pinning pin, _ -> Pin pin
        | Shelving shelf, _ -> Shelf shelf
        | Showing shown, _ -> Visibility shown
        | Delete, _ -> Deleted
        | Hide, _ -> Hidden
        | Place (worktree, branch), _ -> Placed { project = ulid 1 "project000"; place = located worktree branch }
        | Link (worktree, branch), _ -> Linked (located worktree branch)
      in
      ({ id; conversation = conversations.(which); stamp; author = (match step with Answer _ -> Chat.Author.assistant ~model:"replay" | _ -> person machine); change }
        : Chat.Event.t))
    script

let ledger events = List.fold_left (fun ledger event -> Chat.Ledger.add event ledger) Chat.Ledger.empty events

let canonical ledger =
  Yojson.Safe.to_string
    (`List
      (List.map
         (fun (c : Chat.Conversation.t) ->
           `List
             [
               `String (Chat.Ulid.to_string c.id);
               `String c.title;
               `String (Chat.Author.key c.starter);
               `List (List.map (fun (turn : Chat.Conversation.turn) -> `String (Chat.Ulid.to_string turn.id)) c.turns);
               `List (List.map (fun author -> `String (Chat.Author.key author)) c.authors);
               `String (match c.pin with Pinned -> "pinned" | Unpinned -> "unpinned");
               `String (match c.shelf with Active -> "active" | Archived -> "archived");
               `String (match c.visibility with Private -> "private" | Shared -> "shared");
               `String (match c.fate with Live -> "live" | Deleted -> "deleted" | Hidden -> "hidden");
               `Int c.updated.time;
             ])
         (Chat.Ledger.conversations ledger)))

let written events = Yojson.Safe.to_string (`List (List.map Chat.Event.to_json events))

let print_run script = Printf.sprintf "%d steps" (List.length script)

let within check =
  let dir = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-chat-%d-%d" (Unix.getpid ()) (Random.bits ())) in
  Sys.mkdir dir 0o700;
  let rec removed path =
    if Sys.is_directory path then (
      Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
      Sys.rmdir path)
    else Sys.remove path
  in
  Fun.protect ~finally:(fun () -> removed dir) (fun () -> check dir)

let file dir name text =
  let path = Filename.concat dir name in
  Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text);
  path

let turns_of =
  Gen.(
    list_size (int_range 1 12)
      (tup3 (int_range 0 2) (oneof_weighted [ (3, Pbt.utf8); (1, map (String.concat "") (list_size (int_range 50 400) (oneof_list [ "é"; "word "; "中" ]))) ]) bool))

let conversation_of turns =
  let events =
    List.mapi
      (fun at (machine, text, answer) ->
        let id = ulid (1_700_000_000_000 + at) (Printf.sprintf "turn%06d" at) in
        let stamp = Option.get (Chat.Stamp.make ~time:(1_700_000_000_000 + at) ~count:0) in
        let turn : Chat.Event.turn =
          if answer && at > 0 then Answered { reply_to = ulid 1_700_000_000_000 "turn000000"; text; sources = []; tokens = 1 } else Said { text; context = [] }
        in
        ({ id; conversation = conversations.(0); stamp; author = person machine; change = Turn { turn; quoted = None } } : Chat.Event.t))
      turns
  in
  Chat.Conversation.of_events (List.hd events) (List.tl events)

let mint () =
  let counter = ref 0 in
  fun () ->
    incr counter;
    (ulid (1_800_000_000_000 + !counter) (Printf.sprintf "fork%06d" !counter), Option.get (Chat.Stamp.make ~time:(1_800_000_000_000 + !counter) ~count:0))

let leaves json =
  let rec walk = function
    | `String text -> [ text ]
    | `Assoc fields -> List.concat_map (fun (_, value) -> walk value) fields
    | `List items -> List.concat_map walk items
    | _ -> []
  in
  walk json

let unbroken text = String.concat "" (String.split_on_char '\n' (String.concat "" (String.split_on_char '\r' text)))

let contains text piece =
  let n = String.length piece in
  let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
  n > 0 && at 0

let () =
  Pbt.run
    [
      Test.make ~name:"a ULID reads back from its text and keeps its time" ~count:(Pbt.count 500)
        Gen.(pair (int_range 0 0xFFFF_FFFF_FFFF) (string_size (pure 10)))
        (fun (time, entropy) ->
          let id = ulid time entropy in
          Chat.Ulid.time id = time
          && Result.map Chat.Ulid.to_string (Chat.Ulid.of_string (String.lowercase_ascii (Chat.Ulid.to_string id))) = Ok (Chat.Ulid.to_string id)
          && Chat.Ulid.compare (ulid time entropy) (ulid (time + 1) entropy) < 0 || time = 0xFFFF_FFFF_FFFF);
      Test.make ~name:"a place is relative to the main checkout: an absolute or empty worktree is refused" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          match Chat.Event.place ~worktree:text ~branch:(Some "main") with
          | Ok place -> place.worktree = text && text <> "" && not (String.starts_with ~prefix:"/" text)
          | Error (`Event (Bad_place _)) -> text = "" || String.starts_with ~prefix:"/" text
          | Error (`Event _) -> false);
      Test.make ~name:"a clock reading is later than the one before, whatever the wall clock says" ~count:(Pbt.count 500)
        Gen.(list_size (int_range 1 30) (int_range 0 1000))
        (fun walls ->
          snd
            (List.fold_left
               (fun (clock, ordered) now ->
                 let next = Chat.Stamp.next clock ~now in
                 (next, ordered && Chat.Stamp.compare next clock > 0))
               (Chat.Stamp.zero, true) walls));
      Test.make ~name:"merging is commutative, associative and idempotent: three machines converge" ~count:(Pbt.count 300) ~print:print_run run
        (fun script ->
          let events = simulated script in
          let mine machine = ledger (List.filteri (fun at _ -> let m, _, _, _, _ = List.nth script at in m = machine) events) in
          let a = mine 0 and b = mine 1 and c = mine 2 in
          let all = canonical (Chat.Ledger.union (Chat.Ledger.union a b) c) in
          canonical (Chat.Ledger.union a b) = canonical (Chat.Ledger.union b a)
          && all = canonical (Chat.Ledger.union a (Chat.Ledger.union b c))
          && all = canonical (Chat.Ledger.union c (Chat.Ledger.union b a))
          && canonical (Chat.Ledger.union a a) = canonical a
          && all = canonical (Chat.Ledger.union (Chat.Ledger.union a b) (Chat.Ledger.union b c))
          && all = canonical (ledger (List.rev events)));
      Test.make ~name:"any arrival order of the same events gives the same conversations" ~count:(Pbt.count 300) ~print:(fun (script, _) -> print_run script)
        Gen.(pair run (int_range 0 1_000_000))
        (fun (script, seed) ->
          let events = simulated script in
          let shuffled = Gen.generate1 ~rand:(Random.State.make [| seed |]) (Gen.shuffle_list (events @ events)) in
          canonical (ledger events) = canonical (ledger shuffled));
      Test.make ~name:"each register is held by its latest writer, ties broken by author key, then id" ~count:(Pbt.count 300) ~print:print_run run
        (fun script ->
          let events = simulated script in
          let ledger = ledger (List.rev events) in
          List.for_all
            (fun (c : Chat.Conversation.t) ->
              let mine = List.filter (fun (event : Chat.Event.t) -> Chat.Ulid.compare event.conversation c.id = 0) events in
              let newest pick =
                List.fold_left
                  (fun held (event : Chat.Event.t) ->
                    match (pick event.change, held) with
                    | None, _ -> held
                    | Some value, None -> Some (event, value)
                    | Some value, Some ((holder : Chat.Event.t), _) ->
                        let order =
                          match Chat.Stamp.compare event.stamp holder.stamp with
                          | 0 -> ( match String.compare (Chat.Author.key event.author) (Chat.Author.key holder.author) with 0 -> Chat.Ulid.compare event.id holder.id | o -> o)
                          | o -> o
                        in
                        if order > 0 then Some (event, value) else held)
                  None mine
                |> Option.map snd
              in
              Option.fold ~none:true ~some:(fun title -> title = c.title) (newest (function Titled title -> Some title | _ -> None))
              && Option.value ~default:Chat.Event.Private (newest (function Visibility shown -> Some shown | _ -> None)) = c.visibility
              && Option.value ~default:Chat.Event.Unpinned (newest (function Pin pin -> Some pin | _ -> None)) = c.pin
              && Option.value ~default:Chat.Event.Active (newest (function Shelf shelf -> Some shelf | _ -> None)) = c.shelf
              && (c.origin |> Option.map (fun (origin : Chat.Conversation.origin) -> origin.place))
                 = List.find_map
                     (fun (event : Chat.Event.t) -> match event.change with Placed { place; _ } -> Some place | _ -> None)
                     (List.sort Chat.Event.compare mine)
              && List.sort compare c.linked
                 = List.sort_uniq compare (List.filter_map (fun (event : Chat.Event.t) -> match event.change with Linked place -> Some place | _ -> None) mine))
            (Chat.Ledger.conversations ledger));
      Test.make ~name:"a sheet reads back as the events written, sorted, once each" ~count:(Pbt.count 300) ~print:print_run run (fun script ->
          let events = simulated script in
          let read, damage = Chat.Sheet.read (Chat.Sheet.write (events @ List.rev events)) in
          damage = [] && written read = written (List.sort_uniq Chat.Event.compare events));
      Test.make ~name:"an event reads the same from the form it had before 2026-12-14" ~count:(Pbt.count 300) ~print:print_run run (fun script ->
          List.for_all
            (fun event ->
              let written = Chat.Event.to_json event in
              let converted = Older.value Older.chat_event (Older.before Older.chat_event written) in
              Yojson.Safe.equal converted written && Result.map Chat.Event.to_json (Chat.Event.of_json converted) = Ok written)
            (simulated script));
      Test.make ~name:"git's union merge of two sheets, or a conflicted merge, reads back as the CRDT merge" ~count:(Pbt.count 60) ~print:(fun (script, _) -> print_run script)
        Gen.(pair run (list_size (int_range 0 40) (int_range 0 2)))
        (fun (script, sides) ->
          let events = simulated script in
          let side at = Option.value ~default:0 (List.nth_opt sides at) in
          let pick wanted = List.filteri (fun at _ -> side at = 0 || side at = wanted) events in
          let base = List.filteri (fun at _ -> side at = 0) events and ours = pick 1 and theirs = pick 2 in
          within @@ fun dir ->
          let merged ~union ours base theirs =
            let channel =
              Unix.open_process_args_in "git" (Array.of_list ([ "git"; "merge-file"; "-p" ] @ (if union then [ "--union" ] else []) @ [ ours; base; theirs ]))
            in
            let text = In_channel.input_all channel in
            ignore (Unix.close_process_in channel);
            text
          in
          let paths = (file dir "ours" (Chat.Sheet.write ours), file dir "base" (Chat.Sheet.write base), file dir "theirs" (Chat.Sheet.write theirs)) in
          let o, b, t = paths in
          let expected = canonical (Chat.Ledger.union (ledger ours) (ledger theirs)) in
          List.for_all
            (fun union ->
              let events, damage = Chat.Sheet.read (merged ~union o b t) in
              damage = [] && canonical (ledger events) = expected)
            [ true; false ]);
      Test.make ~name:"importing sheets is idempotent and survives reopening the store" ~count:(Pbt.count 40) ~print:print_run run (fun script ->
          let events = simulated script in
          within @@ fun home ->
          Sys.mkdir (Filename.concat home ".teaide") 0o700;
          Sys.mkdir (Filename.concat (Filename.concat home ".teaide") "threads") 0o700;
          let sheet = file (Filename.concat (Filename.concat home ".teaide") "threads") "01JD00000000000000000000ZZ.jsonl" (Chat.Sheet.write events) in
          match Chat.Store.open_ ~home with
          | Error (`Store _) -> false
          | Ok store -> (
              let first = canonical (Chat.Store.ledger store) in
              Unix.utimes sheet 0. 0.;
              let again = Chat.Store.import store in
              let record = Chat.Store.record store events in
              match (again, record, Chat.Store.open_ ~home) with
              | Ok 0, Ok (), Ok reopened ->
                  first = canonical (ledger events)
                  && canonical (Chat.Store.ledger reopened) = first
                  && Chat.Ledger.size (Chat.Store.ledger reopened) = Chat.Ledger.size (ledger events)
              | _ -> false));
      Test.make ~name:"a published sheet never holds a known secret, split across lines, quoted or in context" ~count:(Pbt.count 500)
        ~print:Print.(triple string string string)
        Gen.(
          triple Pbt.utf8
            (map (String.concat "") (list_size (int_range 8 24) (oneof_list [ "a"; "Z"; "9"; "é"; "中"; "\""; "\\"; "'"; "-"; "\n" ])))
            Pbt.utf8)
        (fun (before, secret, after) ->
          match Chat.Redaction.secret secret with
          | None -> true
          | Some known ->
              let split = String.length secret / 2 in
              let broken = String.sub secret 0 split ^ "\r\n" ^ String.sub secret split (String.length secret - split) in
              let event : Chat.Event.t =
                {
                  id = ulid 1 "aaaaaaaaaa";
                  conversation = conversations.(0);
                  stamp = Chat.Stamp.zero;
                  author = person 0;
                  change =
                    Turn
                      {
                        turn = Said { text = before ^ secret ^ after ^ broken; context = [ { source = Of_url { url = "https://x.test/?k=" ^ secret }; fit = Whole; bytes = 3 } ] };
                        quoted = None;
                      };
                }
              in
              match Chat.Redaction.published [ known ] event with
              | Error (`Redaction _) -> false
              | Ok cleaned ->
                  let sheet = Chat.Sheet.write [ cleaned ] in
                  let plain = unbroken secret in
                  let escaped = let quoted = Yojson.Safe.to_string (`String secret) in String.sub quoted 1 (String.length quoted - 2) in
                  (not (contains sheet escaped))
                  && List.for_all
                       (fun line -> line = "" || List.for_all (fun text -> not (contains (unbroken text) plain)) (leaves (Yojson.Safe.from_string line)))
                       (String.split_on_char '\n' sheet));
      Test.make ~name:"a secret that is also a constructor's name leaves every text of an event, or the event is refused where the constructor stands" ~count:(Pbt.count 200)
        ~print:Print.(triple string string string)
        Gen.(triple Pbt.utf8 (oneof_list [ "answered"; "worktree_made"; "selection"; "unanswered"; "person_stopped" ]) Pbt.utf8)
        (fun (before, secret, after) ->
          let reply_to = ulid 1 "bbbbbbbbbb" in
          let turned turn : Chat.Event.t =
            { id = ulid 1 "aaaaaaaaaa"; conversation = conversations.(0); stamp = Chat.Stamp.zero; author = person 0; change = Turn { turn; quoted = Some reply_to } }
          in
          let told (turn : Chat.Event.turn) =
            match turn with
            | Said { text; context = [ { source = Of_selection { path; _ }; _ } ] } -> Some [ text; path ]
            | Answered { text; sources = [ { path; _ } ]; _ } -> Some [ text; path ]
            | Acted (Action_worktree_made { branch; base; path }) -> Some [ branch; base; path ]
            | Unanswered { fault = Ask_stopped { cause = Person_stopped }; _ } -> Some []
            | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> None
          in
          let turns text : Chat.Event.turn list =
            [
              Said { text; context = [ { source = Of_selection { path = text; first = 1; last = 2 }; fit = Whole; bytes = 3 } ] };
              Answered { reply_to; text; sources = [ { path = text; line = None } ]; tokens = 1 };
              Acted (Action_worktree_made { branch = text; base = text; path = text });
              Unanswered { reply_to; fault = Ask_stopped { cause = Person_stopped } };
            ]
          in
          List.for_all2
            (fun turn bare ->
              match Chat.Redaction.published (Option.to_list (Chat.Redaction.secret secret)) (turned turn) with
              | Ok { change = Turn { turn; quoted = Some quoted }; _ } ->
                  Chat.Ulid.compare quoted reply_to = 0
                  && Option.fold ~none:false ~some:(List.for_all (fun text -> (not (contains text secret)) && contains text "[redacted]")) (told turn)
              | Ok _ -> Test.fail_report "the turn became another"
              | Error (`Redaction _) -> contains (Yojson.Safe.to_string (Chat.Event.to_json (turned bare))) secret || Test.fail_report "refused")
            (turns (before ^ secret ^ after))
            (turns ""));
      Test.make ~name:"an event that still holds something shaped like a token is refused" ~count:(Pbt.count 200)
        Gen.(pair Pbt.utf8 (string_size ~gen:(char_range 'a' 'z') (int_range 36 40)))
        (fun (around, tail) ->
          let event : Chat.Event.t =
            { id = ulid 1 "aaaaaaaaaa"; conversation = conversations.(0); stamp = Chat.Stamp.zero; author = person 0; change = Titled (around ^ " ghp_" ^ tail ^ " ") }
          in
          match Chat.Redaction.published [] event with Error (`Redaction (Token_shaped "github_token")) -> true | Ok _ | Error _ -> false);
      Test.make ~name:"a fork copies exactly the turns up to the chosen one and leaves the source alone" ~count:(Pbt.count 300)
        Gen.(pair turns_of (int_range 0 11))
        (fun (turns, pick) ->
          let source = conversation_of turns in
          let at = pick mod List.length source.turns in
          let through = (List.nth source.turns at).id in
          match Chat.Fork.events ~source ~through ~author:(person 2) (mint ()) with
          | Error (`Fork _) -> false
          | Ok (id, events) ->
              let forked = Chat.Conversation.of_events (List.hd events) (List.tl events) in
              let prefix = List.filteri (fun index _ -> index <= at) source.turns in
              Chat.Ulid.compare forked.id id = 0
              && List.length forked.turns = at + 1
              && List.for_all2
                   (fun (copy : Chat.Conversation.turn) (original : Chat.Conversation.turn) ->
                     copy.turn = original.turn && Chat.Author.key copy.author = Chat.Author.key original.author && copy.quoted = Some original.id
                     && Chat.Ulid.compare copy.id original.id <> 0)
                   forked.turns prefix
              && forked.fork = Some { source = source.id; through }
              && Chat.Author.key forked.starter = Chat.Author.key (person 2)
              && (match Chat.Fork.events ~source ~through:(ulid 9 "nonexisten") ~author:(person 2) (mint ()) with Error (`Fork _) -> true | Ok _ -> false));
      Test.make ~name:"a follow-up recalls the newest turns that fit, each cut on a UTF-8 boundary" ~count:(Pbt.count 500)
        Gen.(triple turns_of (int_range 0 600) (int_range 0 2000))
        (fun (turns, item, total) ->
          let source = conversation_of turns in
          let kept = Chat.Recall.kept ~item ~total source.turns in
          let text (turn : Chat.Conversation.turn) = match turn.turn with Said { text; _ } | Answered { text; _ } -> text | Unanswered _ -> "(not answered)" | Moved { into; _ } -> "(moved to " ^ into ^ ")" | Acted _ -> "(acted)" in
          let suffix = List.filteri (fun index _ -> index >= List.length source.turns - List.length kept) source.turns in
          List.fold_left (fun sum (recalled : Chat.Recall.recalled) -> sum + String.length recalled.text) 0 kept <= total
          && List.for_all (fun (recalled : Chat.Recall.recalled) -> String.length recalled.text <= item && String.starts_with ~prefix:recalled.text (text recalled.turn) && String.is_valid_utf_8 recalled.text) kept
          && List.map (fun (recalled : Chat.Recall.recalled) -> recalled.turn.id) kept = List.map (fun (turn : Chat.Conversation.turn) -> turn.id) suffix
          && (min item total < 4 || kept <> []));
      Test.make ~name:"migrating Ask questions is idempotent: one conversation per question, its answer replying to it" ~count:(Pbt.count 300)
        Gen.(list_size (int_range 0 12) (tup3 (int_range 0 3) Pbt.utf8 (oneof_list [ `Answered; `Failed; `Asking; `Threaded ])))
        (fun questions ->
          let log =
            List.concat
              (List.mapi
                 (fun at (_, text, fate) ->
                   let question = Protocol.Question_id (Printf.sprintf "k%d" at) in
                   let event seq body : Protocol.event = { seq; ts = 1_700_000_000. +. float_of_int seq; session = Session_id "s"; body } in
                   let asked conversation = event (at * 3) (Question_asked { question; text; items = []; conversation; turn = None }) in
                   match fate with
                   | `Answered -> [ asked None; event ((at * 3) + 1) (Question_answered { question; answer = text; sources = []; tokens = 3; cost_usd = None }) ]
                   | `Failed -> [ asked None; event ((at * 3) + 1) (Question_failed { question; fault = Ask_unanswered }) ]
                   | `Asking -> [ asked None ]
                   | `Threaded -> [ asked (Some (Conversation_id "01JD00000000000000000000AA")) ])
                 questions)
          in
          let identity : Chat.Home.identity = { project = ulid 1_700_000_000_000 "project000"; checkout = ulid 1_700_000_000_000 "replica000" } in
          let once = Chat.Migration.events ~identity ~asker:(person 0) log and twice = Chat.Migration.events ~identity ~asker:(person 0) log in
          let both = ledger (once @ twice) in
          let expected = List.length (List.filter (fun (_, _, fate) -> fate <> `Threaded) questions) in
          written once = written twice
          && Chat.Ledger.size both = List.length once
          && List.length (Chat.Ledger.conversations both) = expected
          && List.for_all (fun (c : Chat.Conversation.t) -> Option.map (fun (origin : Chat.Conversation.origin) -> origin.place.worktree) c.origin = Some ".") (Chat.Ledger.conversations both)
          && List.for_all
               (fun (c : Chat.Conversation.t) ->
                 match c.turns with
                 | [ { turn = Said _; _ } ] -> true
                 | [ { turn = Said _; id = said; _ }; { turn = Answered { reply_to; _ } | Unanswered { reply_to; _ }; _ } ] -> Chat.Ulid.compare reply_to said = 0
                 | _ -> false)
               (Chat.Ledger.conversations both));
    ]
