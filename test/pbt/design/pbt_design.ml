open QCheck2

let data = "../../../skills/ui-ux-pro-max/data"

let words = [ "dark"; "dense"; "table"; "chart"; "focus"; "modal"; "error"; "form"; "minimal"; "glass"; "brutal"; "trend"; "time"; "series"; "é"; "a"; "the" ]

let cell = Gen.(map (String.concat " ") (list_size (int_range 0 4) (oneof_list words)))

let corpus =
  Gen.(
    int_range 1 4 >>= fun columns ->
    map
      (fun rows -> (List.init columns (fun at -> Printf.sprintf "C%d" at), rows))
      (list_size (int_range 0 25) (list_size (pure columns) cell)))

let table (header, rows) = Design.Search.Table.make ~header ~searched:header rows

let csv_field = Gen.(oneof [ Pbt.utf8; oneof_list [ ""; ","; "\""; "\"\""; "a,b"; "line\nbreak"; "\r\n"; " spaced " ] ])
let records = Gen.(list_size (int_range 0 6) (list_size (int_range 1 5) csv_field))

let channel = Gen.(map float_of_int (int_range 0 255))
let opaque = Gen.(map3 (fun red green blue -> Design.Colour.make ~red ~green ~blue ~alpha:1.) channel channel channel)
let css (colour : Design.Colour.t) = Printf.sprintf "rgb(%g, %g, %g)" colour.red colour.green colour.blue
let colour text = match Design.Colour.of_css text with Some colour -> colour | None -> Test.fail_reportf "%S is not a colour" text

let shot_id =
  Gen.(
    map
      (fun (seq, width) -> match Design.Shot.Id.of_string (Printf.sprintf "sh%d-%dx900" seq width) with Some id -> id | None -> Test.fail_report "an id")
      (pair (int_range 0 9999) (int_range 200 4096)))

let piece =
  Gen.(
    oneof
      [
        map (fun text -> Design.Shot.Words text) (oneof [ Pbt.utf8; oneof_list [ "<teaide-shot id=\"x"; "<teaide-shot"; "\"/ >"; "<teaide-shot id=\"BAD\"/>" ] ]);
        map (fun id -> Design.Shot.Shown id) shot_id;
      ])

let rec merged = function
  | Design.Shot.Words a :: Design.Shot.Words b :: rest -> merged (Design.Shot.Words (a ^ b) :: rest)
  | Design.Shot.Words "" :: rest -> merged rest
  | first :: rest -> first :: merged rest
  | [] -> []

let printed pieces = String.concat "" (List.map (function Design.Shot.Words text -> text | Shown id -> Design.Shot.marker id) pieces)

let text_json ~where ~colour ~background =
  `Assoc
    [
      ("where", `String where);
      ("text", `String "words");
      ("chars", `Int 30);
      ("size", `Float 14.);
      ("weight", `Int 400);
      ("line", `Float 20.);
      ("color", `String colour);
      ("backgrounds", `List [ `String background ]);
      ("heading", `Bool false);
    ]

let measured ~texts ~spacing ~page =
  `Assoc
    [
      ("viewport", `Assoc [ ("width", `Int 1000); ("height", `Int 800) ]);
      ("page", `Assoc [ ("width", `Int page); ("height", `Int 800) ]);
      ("texts", `List texts);
      ("spacing", `List (List.map (fun value -> `Assoc [ ("where", `String "div"); ("property", `String "gap"); ("value", `Float value) ]) spacing));
      ("overflows", `List []);
      ( "targets",
        `List (List.map (fun (w, h) -> `Assoc [ ("where", `String "button"); ("width", `Float w); ("height", `Float h) ]) [ (16., 16.); (32., 32.) ]) );
      ("states", `Assoc [ ("loading", `Int 0); ("errors", `Int 0); ("empty", `Int 0); ("emptied", `List []) ]);
    ]

let hosts =
  [ "localhost"; "127.0.0.1"; "127.1.2.3"; "[::1]"; "localhost:3000"; "127.0.0.1:8080"; "127.0.0.1.example.com"; "localhost.example.com"; "example.com";
    "user@example.com"; "localhost@example.com"; "example.com@localhost"; "127.0.0.256"; "[::2]"; "10.0.0.1"; "0.0.0.0"; "localhost:99999"; "localhost:";
    "localhost:x" ]

let tallies =
  Gen.(
    map
      (fun rounds -> List.mapi (fun round (must_fix, should_fix, consider) -> (round, { Design.Rounds.must_fix; should_fix; consider })) rounds)
      (list_size (int_range 1 6) (triple (int_range 0 2) (int_range 0 3) (int_range 0 3))))

let preference = Gen.oneof_list Design.Rounds.[ First; Second; Neither ]
let wheres = [ "header > h1"; "header > div > p"; "tbody > tr > td.x"; "main > section"; "body > main"; "div.strip > div.fact" ]
let check = Gen.oneof_list Design.Critique.checks
let severity = Gen.oneof_list Design.Critique.[ Must_fix; Should_fix; Consider; Verify ]

let finding =
  Gen.map3
    (fun check severity places -> { Design.Critique.check; severity; summary = "measured"; places })
    check severity
    (Gen.list_size (Gen.int_range 0 3) (Gen.oneof_list wheres))

let chain = Gen.map (fun picked -> List.filteri (fun at _ -> List.mem at picked) wheres) (Gen.list_size (Gen.int_range 1 3) (Gen.int_range 0 5))

let claim =
  Gen.map3
    (fun check (x, y) probed -> ({ Design.Critic.summary = "seen"; x; y; check }, Option.map (fun chain -> { Design.Critic.where = List.hd chain; chain }) probed))
    check
    (Gen.pair (Gen.float_range 0. 2000.) (Gen.float_range 0. 2000.))
    (Gen.option (Gen.map (function [] -> [ List.hd wheres ] | chain -> chain) chain))

let element =
  Gen.map3
    (fun key (x, y, width, height) styles -> { Design.Styles.key; where = key; text = ""; box = { x; y; width; height }; styles })
    (Gen.oneof_list [ "html:1/body:1"; "html:1/body:1/div:1"; "html:1/body:1/div:1/p:1"; "html:1/body:1/div:2"; "html:1/body:1/div:2/span:1"; "html:1/body:1/main:1" ])
    (Gen.quad (Gen.float_range 0. 400.) (Gen.float_range 0. 400.) (Gen.float_range 1. 400.) (Gen.float_range 1. 400.))
    (Gen.list_size (Gen.int_range 0 3) (Gen.pair (Gen.oneof_list [ "color"; "gap"; "font-size" ]) (Gen.oneof_list [ "1px"; "2px"; "red" ])))

let snapshot = Gen.map Design.Styles.make (Gen.list_size (Gen.int_range 0 8) element)

let () =
  let order (tally : Design.Rounds.tally) = (tally.must_fix, tally.should_fix, tally.consider) in
  let rounds_print = Print.(list (pair int (fun (tally : Design.Rounds.tally) -> Printf.sprintf "%d/%d/%d" tally.must_fix tally.should_fix tally.consider))) in
  Pbt.run
    [
      Test.make ~name:"a search of the design data written from its type reads back the same, under a word the data knows" ~count:(Pbt.count 300)
        Gen.(
          tup5
            (oneof_list Studio.[ Style; Palette; Typography; Ux; Chart; Product; Stack ])
            (option Pbt.utf8) (option (oneof_list Design.Search.Domain.stacks)) (option (int_range 0 80)) (option (int_range 0 80)))
        (fun (domain, query, stack, limit, row) ->
          let asked = { Studio.domain; query; stack; limit; row } in
          let json = Studio.searching_to_json asked in
          Studio.searching_of_json json = asked
          && Option.is_some (Design.Search.Domain.of_string ~stack (Yojson.Basic.Util.(to_string (member "domain" json)))) = (domain <> Stack || stack <> None));
      Test.make ~name:"a claim stays, to verify at the element at its point, only when something is there and no measurement of its check names it"
        ~count:(Pbt.count 500) ~print:(fun _ -> "claims")
        Gen.(pair (list_size (int_range 0 6) finding) (list_size (int_range 0 6) claim))
        (fun (measured, claims) ->
          let seen = Design.Critic.verified ~measured claims in
          let covered ((claim : Design.Critic.claim), (probed : Design.Critic.probed)) =
            List.exists (fun (finding : Design.Critique.finding) -> finding.check = claim.check && List.exists (fun place -> List.mem place probed.chain) finding.places) measured
          in
          let kept = List.filter_map (fun (claim, probed) -> Option.bind probed (fun probed -> if covered (claim, probed) then None else Some (claim, probed))) claims in
          List.length seen = List.length kept
          && List.for_all2
               (fun (finding : Design.Critique.finding) ((claim : Design.Critic.claim), (probed : Design.Critic.probed)) ->
                 finding.severity = Verify && finding.check = claim.check && finding.places = [ probed.where ])
               seen kept);
      Test.make ~name:"the critic keeps every must-fix finding, drops only what it calls no defect, and its answer reads back as written"
        ~count:(Pbt.count 300) ~print:(fun _ -> "answer")
        Gen.(pair (list_size (int_range 0 8) finding) (pair (list_size (int_range 0 8) (pair (int_range 1 9) bool)) (list_size (int_range 0 4) claim)))
        (fun (findings, (verdicts, claims)) ->
          let items = Design.Critic.checklist findings in
          let verdicts = List.fold_left (fun kept (id, defect) -> if List.mem_assoc id kept then kept else kept @ [ (id, if defect then Design.Critic.Defect else No_defect) ]) [] verdicts in
          let written =
            `Assoc
              [
                ("items", `List (List.map (fun (id, verdict) -> `Assoc [ ("id", `Int id); ("verdict", `String (match verdict with Design.Critic.Defect -> "defect" | No_defect -> "no_defect")) ]) verdicts));
                ( "claims",
                  `List
                    (List.map
                       (fun ((claim : Design.Critic.claim), _) ->
                         `Assoc [ ("summary", `String claim.summary); ("x", `Float claim.x); ("y", `Float claim.y); ("check", `String (Design.Critique.check_name claim.check)) ])
                       claims) );
              ]
          in
          match Design.Critic.read ("Here:\n```json\n" ^ Yojson.Safe.to_string written ^ "\n```") with
          | Error (`Critic report) -> Test.fail_reportf "unread: %s" report
          | Ok answer ->
              answer.verdicts = verdicts
              && answer.claims = List.map fst claims
              &&
              let kept = Design.Critic.confirmed items answer in
              List.for_all
                (fun (item : Design.Critic.item) ->
                  List.memq item.finding kept
                  = (item.finding.severity = Must_fix || List.assoc_opt item.number verdicts <> Some Design.Critic.No_defect))
                items
              && List.for_all (fun (item : Design.Critic.item) -> item.finding.severity <> Verify) items);
      Test.make ~name:"a snapshot against itself changes nothing, and swapping the two swaps what was added and removed and reverses every change"
        ~count:(Pbt.count 300) ~print:(fun _ -> "snapshots") (Gen.pair snapshot snapshot)
        (fun (a, b) ->
          let same = Design.Styles.diff ~before:a ~after:a and forth = Design.Styles.diff ~before:a ~after:b and back = Design.Styles.diff ~before:b ~after:a in
          let keys elements = List.sort compare (List.map (fun (element : Design.Styles.element) -> element.key) elements) in
          same.changed = [] && same.added = [] && same.removed = []
          && keys forth.added = keys back.removed
          && keys forth.removed = keys back.added
          && List.sort compare (List.map (fun (change : Design.Styles.changed) -> change.element.key) forth.changed)
             = List.sort compare (List.map (fun (change : Design.Styles.changed) -> change.element.key) back.changed)
          && List.for_all
               (fun (change : Design.Styles.changed) ->
                 match List.find_opt (fun (other : Design.Styles.changed) -> other.element.key = change.element.key) back.changed with
                 | None -> false
                 | Some other ->
                     List.sort compare (List.map (fun (name, (old, fresh)) -> (name, (fresh, old))) change.restyled) = List.sort compare other.restyled
                     && Option.map (fun (moved : Design.Styles.box) -> (-.moved.x, -.moved.y, -.moved.width, -.moved.height)) change.moved
                        = Option.map (fun (moved : Design.Styles.box) -> (moved.x, moved.y, moved.width, moved.height)) other.moved)
               forth.changed);
      Test.make ~name:"a point falls on the deepest element whose box holds it, with its ancestors, or on nothing" ~count:(Pbt.count 300)
        ~print:(fun _ -> "point") (Gen.pair snapshot (Gen.pair (Gen.float_range 0. 800.) (Gen.float_range 0. 800.)))
        (fun (snapshot, (x, y)) ->
          let holding = List.filter (fun (element : Design.Styles.element) -> x >= element.box.x && x <= element.box.x +. element.box.width && y >= element.box.y && y <= element.box.y +. element.box.height) (Design.Styles.elements snapshot) in
          let depth (element : Design.Styles.element) = List.length (String.split_on_char '/' element.key) in
          match (Design.Styles.at snapshot ~x ~y, holding) with
          | None, [] -> true
          | None, _ :: _ | Some _, [] -> false
          | Some probed, _ :: _ ->
              List.exists (fun (element : Design.Styles.element) -> element.where = probed.where && List.for_all (fun other -> depth other <= depth element) holding) holding
              && List.hd probed.chain = probed.where);
      Test.make ~name:"the best round is one of the rounds and none has a smaller tally, whatever the critic prefers" ~count:(Pbt.count 500)
        ~print:Print.(pair rounds_print (list (pair (pair int int) (fun _ -> "pref"))))
        Gen.(pair tallies (list_size (pure 36) (pair (pair (int_range 0 5) (int_range 0 5)) preference)))
        (fun (rounds, table) ->
          let prefer a b = Option.value ~default:Design.Rounds.Neither (List.assoc_opt (a, b) table) in
          let best, tally = Design.Rounds.best ~prefer (List.hd rounds, List.tl rounds) in
          List.mem (best, tally) rounds && List.for_all (fun (_, other) -> compare (order other) (order tally) >= 0) rounds);
      Test.make ~name:"with no preference the earliest of the fewest findings wins, not the last" ~count:(Pbt.count 500) ~print:rounds_print tallies
        (fun rounds ->
          let best, tally = Design.Rounds.best ~prefer:(fun _ _ -> Design.Rounds.Neither) (List.hd rounds, List.tl rounds) in
          let least = List.fold_left (fun least (_, other) -> min least (order other)) (order tally) rounds in
          order tally = least && best = fst (List.find (fun (_, other) -> order other = least) rounds));
      Test.make ~name:"a round strictly better than every other wins against any preference" ~count:(Pbt.count 300)
        ~print:Print.(pair rounds_print int)
        Gen.(pair tallies (int_range 0 5))
        (fun (rounds, picked) ->
          let picked = picked mod List.length rounds in
          let rounds = List.map (fun (round, tally) -> if round = picked then (round, { Design.Rounds.must_fix = 0; should_fix = 0; consider = 0 }) else (round, { tally with Design.Rounds.consider = tally.Design.Rounds.consider + 1 })) rounds in
          fst (Design.Rounds.best ~prefer:(fun _ _ -> Design.Rounds.Second) (List.hd rounds, List.tl rounds)) = picked
          && fst (Design.Rounds.best ~prefer:(fun _ _ -> Design.Rounds.First) (List.hd rounds, List.tl rounds)) = picked);
      Test.make ~name:"between equal tallies the critic's preference decides when both orders agree" ~count:(Pbt.count 200)
        ~print:Print.(pair (fun _ -> "shown") (fun _ -> "swapped"))
        Gen.(pair preference preference)
        (fun (shown, swapped) ->
          let tally = { Design.Rounds.must_fix = 1; should_fix = 0; consider = 0 } in
          let agreed = Design.Rounds.agreed ~shown ~swapped in
          let best = fst (Design.Rounds.best ~prefer:(fun _ _ -> agreed) ((0, tally), [ (1, tally) ])) in
          (match (shown, swapped) with
          | First, Second -> agreed = First && best = 0
          | Second, First -> agreed = Second && best = 1
          | _ -> agreed = Neither && best = 0)
          && Design.Rounds.agreed ~shown:swapped ~swapped:shown
             = (match agreed with First -> Second | Second -> First | Neither -> Neither));
      Test.make ~name:"contrast is symmetric, between 1 and 21, 1 for a colour with itself and 21 for black on white" ~count:(Pbt.count 500)
        ~print:Print.(pair string string)
        Gen.(map (fun (a, b) -> (css a, css b)) (pair opaque opaque))
        (fun (a, b) ->
          let a = colour a and b = colour b in
          let ratio = Design.Colour.contrast a b in
          Float.abs (ratio -. Design.Colour.contrast b a) < 1e-9
          && ratio >= 1. && ratio <= 21.0001
          && Float.abs (Design.Colour.contrast a a -. 1.) < 1e-9
          && Float.abs (Design.Colour.contrast (colour "#000") (colour "#ffffff") -. 21.) < 1e-6
          && Design.Colour.of_css (Design.Colour.to_hex a) = Some a);
      Test.make ~name:"an opaque colour over anything is itself; a transparent one changes nothing" ~count:(Pbt.count 300)
        ~print:Print.(pair string string)
        Gen.(map (fun (a, b) -> (css a, css b)) (pair opaque opaque))
        (fun (a, b) ->
          let a = colour a and b = colour b in
          Design.Colour.over a b = a && Design.Colour.over (colour "transparent") b = b);
      Test.make ~name:"a DESIGN.md tokens block round-trips its scales and inset, and off finds exactly the values more than half a pixel from every step"
        ~count:(Pbt.count 300) ~print:Print.(quad (list float) (list float) float float)
        Gen.(
          quad
            (list_size (int_range 1 8) (map float_of_int (int_range 4 96)))
            (list_size (int_range 1 6) (map float_of_int (int_range 10 64)))
            (map (fun tenth -> float_of_int tenth /. 10.) (int_range 0 1000))
            (map float_of_int (int_range 1 48)))
        (fun (spacing, type_sizes, value, inset) ->
          let scale = Design.Scale.of_design_md ("# Design\n\nSome words.\n\n" ^ Design.Scale.tokens ~spacing ~type_sizes ~inset ^ "\nMore.\n") in
          scale.source = Design.Scale.Design_md
          && scale.inset = inset
          && Design.Scale.carbon.inset = 16.
          && List.for_all (fun step -> List.mem step scale.spacing) spacing
          && scale.type_sizes = List.sort_uniq Float.compare type_sizes
          && Option.is_none (Design.Scale.off scale.type_sizes value) = List.exists (fun step -> Float.abs (step -. value) <= 0.5) scale.type_sizes
          && (Design.Scale.of_design_md "no tokens here").source = Design.Scale.Carbon);
      Test.make ~name:"a page target is only ever on loopback; files never climb out; widgets are module names" ~count:(Pbt.count 1000)
        ~print:Print.string
        Gen.(
          map3
            (fun scheme host rest -> scheme ^ host ^ rest)
            (oneof_list [ "http://"; "https://"; "HTTP://"; "ftp://"; "file://"; "ws://"; ""; "javascript:" ])
            (oneof_list hosts)
            (oneof_list [ ""; "/"; "/page?x=1#y"; "/a/b"; "?q"; "#f"; "@example.com"; "\\@example.com" ]))
        (fun url ->
          let authority rest = List.hd (String.split_on_char '#' (List.hd (String.split_on_char '?' (List.hd (String.split_on_char '/' rest))))) in
          (match Design.Target.page url with
          | Some (Design.Target.Page _) ->
              let lowered = String.lowercase_ascii url in
              Option.fold ~none:false
                ~some:(fun rest ->
                  let written = authority rest in
                  (not (String.contains written '@'))
                  && List.exists (fun host -> written = host || String.starts_with ~prefix:(host ^ ":") written) [ "localhost"; "127.0.0.1"; "127.1.2.3"; "[::1]" ])
                (List.find_map
                   (fun scheme ->
                     if String.starts_with ~prefix:scheme lowered then Some (String.sub lowered (String.length scheme) (String.length lowered - String.length scheme)) else None)
                   [ "http://"; "https://" ])
          | Some _ -> false
          | None -> true)
          && Option.is_none (Design.Target.file ("../" ^ url))
          && Option.is_none (Design.Target.file ("/" ^ url))
          && Option.is_none (Design.Target.widget ("a" ^ url)));
      Test.make ~name:"shot markers round-trip: words and shots print and parse back, and nothing else becomes a shot" ~count:(Pbt.count 500)
        ~print:printed
        Gen.(list_size (int_range 0 6) piece)
        (fun pieces -> merged (Design.Shot.pieces (printed pieces)) = merged pieces);
      Test.make ~name:"the critique: a contrast finding exactly when a text is under its minimum, off-scale spacing counted, sideways scroll a must-fix"
        ~count:(Pbt.count 300)
        ~print:Print.(triple (list (pair string string)) (list float) int)
        Gen.(triple (list_size (int_range 0 6) (pair (map css opaque) (map css opaque))) (list_size (int_range 0 8) (map float_of_int (int_range 1 50))) (int_range 900 1100))
        (fun (pairs, spacing, page) ->
          let texts = List.mapi (fun at (colour, background) -> text_json ~where:(Printf.sprintf "p%d" at) ~colour ~background) pairs in
          let findings = Design.Critique.judge Design.Scale.carbon (Design.Critique.measured (measured ~texts ~spacing ~page)) in
          let of_check check = List.filter (fun (finding : Design.Critique.finding) -> finding.check = check) findings in
          let failing = List.filter (fun (one, other) -> Design.Colour.contrast (colour one) (colour other) +. 0.005 < 4.5) pairs in
          let off = List.filter (fun value -> Option.is_some (Design.Scale.off Design.Scale.carbon.spacing value)) spacing in
          List.length (of_check Contrast) = (match failing with [] -> 0 | _ :: _ -> 1)
          && List.length (of_check Spacing) = (match off with [] -> 0 | _ :: _ -> 1)
          && List.for_all (fun (finding : Design.Critique.finding) -> String.starts_with ~prefix:(string_of_int (List.length off) ^ " of ") finding.summary) (of_check Spacing)
          && List.exists (fun (finding : Design.Critique.finding) -> finding.check = Overflow && finding.severity = Must_fix) findings = (page > 1001)
          && List.length (List.filter (fun (finding : Design.Critique.finding) -> finding.severity = Verify) (of_check States)) = 1
          && List.exists (fun (finding : Design.Critique.finding) -> String.starts_with ~prefix:"1 of 2 interactive" finding.summary) (of_check Density));
      Test.make ~name:"the critique: one hand_made finding for each way a text is drawn with characters, none for plain words" ~count:(Pbt.count 300)
        ~print:Print.(list string)
        Gen.(
          list_size (int_range 0 8)
            (oneof_list
               [ "Name | Params | Row"; "┌──┐"; "+--+--+"; "███░░░ 50%"; "[x] done"; "[ ] todo"; "✅ pass"; "❌ fail"; "Run tests"; "3 errors"; "test/a.sql:3"; "a|b" ]))
        (fun words ->
          let texts =
            List.mapi
              (fun at text ->
                match text_json ~where:(Printf.sprintf "p%d" at) ~colour:"rgb(0, 0, 0)" ~background:"rgb(255, 255, 255)" with
                | `Assoc fields -> `Assoc (List.map (fun (key, value) -> (key, if key = "text" then `String text else value)) fields)
                | other -> other)
              words
          in
          let kind = function
            | "Name | Params | Row" -> Some `Pipes
            | "┌──┐" | "+--+--+" -> Some `Box
            | "███░░░ 50%" -> Some `Blocks
            | "[x] done" | "[ ] todo" -> Some `Brackets
            | "✅ pass" | "❌ fail" -> Some `Emoji
            | _ -> None
          in
          let findings = Design.Critique.judge Design.Scale.carbon (Design.Critique.measured (measured ~texts ~spacing:[] ~page:1000)) in
          List.length (List.filter (fun (finding : Design.Critique.finding) -> finding.check = Hand_made && finding.severity = Should_fix) findings)
          = List.length (List.sort_uniq compare (List.filter_map kind words)));
      Test.make ~name:"the critique: a block under a heading drawn three times word for word is a must-fix, twice with content a should-fix, once nothing" ~count:(Pbt.count 300)
        ~print:Print.(list (pair string (list string)))
        Gen.(list_size (int_range 0 7) (pair (oneof_list [ "Field"; "Score"; "Bird" ]) (list_size (int_range 0 2) (oneof_list [ "0"; "Press space"; "Pipes" ]))))
        (fun blocks ->
          let texts =
            List.concat
              (List.mapi
                 (fun at (heading, words) ->
                   List.mapi
                     (fun line text ->
                       match text_json ~where:(Printf.sprintf "b%d-%d" at line) ~colour:"rgb(0, 0, 0)" ~background:"rgb(255, 255, 255)" with
                       | `Assoc fields ->
                           `Assoc
                             (List.map
                                (fun (key, value) -> match key with "text" -> (key, `String text) | "heading" -> (key, `Bool (line = 0)) | _ -> (key, value))
                                fields)
                       | other -> other)
                     (heading :: words))
                 blocks)
          in
          let findings = Design.Critique.judge Design.Scale.carbon (Design.Critique.measured (measured ~texts ~spacing:[] ~page:1000)) in
          let expected =
            List.filter_map
              (fun ((_, words) as block) ->
                match (List.length (List.filter (( = ) block) blocks), words) with
                | count, _ when count >= 3 -> Some Design.Critique.Must_fix
                | 2, _ :: _ -> Some Should_fix
                | _ -> None)
              (List.sort_uniq compare blocks)
          in
          List.sort compare (List.filter_map (fun (finding : Design.Critique.finding) -> match finding.check with Repeated -> Some finding.severity | _ -> None) findings)
          = List.sort compare expected);
      Test.make
        ~name:
          "the critique's insets: one inset finding exactly when a line is closer than the inset to its region's side, a should-fix when one touches it; one alignment finding exactly when a block is more than 1 px off its heading's edge; one for broken words"
        ~count:(Pbt.count 500)
        ~print:Print.(quad (list (pair float float)) (list float) (list string) float)
        Gen.(
          quad
            (list_size (int_range 0 8) (pair (map (fun tenth -> float_of_int tenth /. 10.) (int_range 0 400)) (map (fun tenth -> float_of_int tenth /. 10.) (int_range 0 400))))
            (list_size (int_range 0 6) (map (fun tenth -> float_of_int tenth /. 10.) (int_range (-400) 400)))
            (list_size (int_range 0 4) (oneof_list [ "Severity"; "Assignee"; "Problem"; "Deploys" ]))
            (map float_of_int (int_range 8 24)))
        (fun (lines, offsets, words, inset) ->
          let json =
            `Assoc
              [
                ("viewport", `Assoc [ ("width", `Int 1000); ("height", `Int 800) ]);
                ("page", `Assoc [ ("width", `Int 1000); ("height", `Int 800) ]);
                ( "insets",
                  `List
                    (List.mapi
                       (fun at (left, right) ->
                         `Assoc [ ("where", `String (Printf.sprintf "span%d" at)); ("text", `String "Jira backlog"); ("left", `Float left); ("right", `Float right); ("region", `String "div.wb-document") ])
                       lines) );
                ("edges", `List (List.map (fun offset -> `Assoc [ ("where", `String "div.w-table"); ("heading", `String "Jira backlog"); ("offset", `Float offset) ]) offsets));
                ("breaks", `List (List.map (fun word -> `Assoc [ ("where", `String "cds-table-header-cell"); ("word", `String word); ("label", `String word) ]) words));
                ("states", `Assoc [ ("loading", `Int 0); ("errors", `Int 0); ("empty", `Int 0); ("emptied", `List []) ]);
              ]
          in
          let scale = Design.Scale.of_design_md (Design.Scale.tokens ~spacing:[ 4.; 8.; 16. ] ~type_sizes:[ 12.; 14. ] ~inset) in
          let findings = Design.Critique.judge scale (Design.Critique.measured json) in
          let of_check check = List.filter (fun (finding : Design.Critique.finding) -> finding.check = check) findings in
          let close = List.filter (fun (left, right) -> Float.min left right < inset -. 0.5) lines in
          let touching = List.exists (fun (left, right) -> Float.min left right < 4.) close in
          let off = List.filter (fun offset -> Float.abs offset > 1.) offsets in
          (match of_check Inset with
          | [] -> close = []
          | [ finding ] ->
              close <> []
              && String.starts_with ~prefix:(string_of_int (List.length close) ^ " texts") finding.summary
              && (finding.severity = Should_fix) = touching
              && List.length finding.places <= 5
          | _ :: _ :: _ -> false)
          && (match of_check Alignment with [] -> off = [] | [ finding ] -> off <> [] && String.starts_with ~prefix:(string_of_int (List.length off) ^ " blocks") finding.summary | _ :: _ :: _ -> false)
          && match of_check Word_breaks with [] -> words = [] | [ finding ] -> words <> [] && finding.severity = Should_fix | _ :: _ :: _ -> false);
      Test.make
        ~name:
          "the critique's vertical checks: one clipped-text finding exactly when a line is cut or covered; one gaps finding exactly when a hole is wider than the scale's largest step up to 48 px, give or take 4 px of line box; one field finding exactly when an icon or a field is more than 1 px astray"
        ~count:(Pbt.count 500)
        ~print:Print.(quad (list string) (list float) (list float) (list float))
        Gen.(
          quad
            (list_size (int_range 0 4) (oneof_list [ "cut"; "covered" ]))
            (list_size (int_range 0 6) (map (fun tenth -> float_of_int tenth /. 10.) (int_range 0 2000)))
            (list_size (int_range 0 4) (map (fun tenth -> float_of_int tenth /. 10.) (int_range 0 400)))
            (list_size (int_range 1 6) (map float_of_int (int_range 2 64))))
        (fun (cuts, holes, strays, spacing) ->
          let json =
            `Assoc
              [
                ("viewport", `Assoc [ ("width", `Int 1000); ("height", `Int 800) ]);
                ("page", `Assoc [ ("width", `Int 1000); ("height", `Int 800) ]);
                ("clipped", `List (List.map (fun kind -> `Assoc [ ("where", `String "h3"); ("text", `String "Sessions"); ("by", `String "x-layer"); ("kind", `String kind) ]) cuts));
                ("gaps", `List (List.map (fun hole -> `Assoc [ ("where", `String "cds-search"); ("after", `String "h3"); ("hole", `Float hole) ]) holes));
                ("fields", `List (List.map (fun past -> `Assoc [ ("where", `String "input"); ("past", `Float past); ("kind", `String "icon") ]) strays));
                ("states", `Assoc [ ("loading", `Int 0); ("errors", `Int 0); ("empty", `Int 0); ("emptied", `List []) ]);
              ]
          in
          let scale = Design.Scale.of_design_md (Design.Scale.tokens ~spacing ~type_sizes:[ 12.; 14. ] ~inset:16.) in
          let largest = List.fold_left Float.max 0. (List.filter (fun step -> step <= 48.) scale.spacing) in
          let findings = Design.Critique.judge scale (Design.Critique.measured json) in
          let of_check check = List.filter (fun (finding : Design.Critique.finding) -> finding.check = check) findings in
          let wide = List.filter (fun hole -> hole > largest +. 4.) holes in
          let astray = List.filter (fun past -> past > 1.) strays in
          (match of_check Clipped_text with [] -> cuts = [] | [ finding ] -> cuts <> [] && finding.severity = Should_fix | _ :: _ :: _ -> false)
          && (match of_check Gaps with
             | [] -> wide = []
             | [ finding ] -> wide <> [] && String.starts_with ~prefix:(string_of_int (List.length wide) ^ " holes") finding.summary
             | _ :: _ :: _ -> false)
          && match of_check Field_icons with [] -> astray = [] | [ finding ] -> astray <> [] && List.length finding.places <= 5 | _ :: _ :: _ -> false);
      Test.make
        ~name:
          "the Carbon rules on a widget: a finding exactly for each plain kind the rulebook filed of its four rules, must-fix for C-GRID-21 and should-fix for the rest, at most five places, said to the person without the rulebook's words"
        ~count:(Pbt.count 500)
        ~print:Print.(pair int (list (triple string string string)))
        Gen.(
          pair (int_range 200 1600)
            (list_size (int_range 0 12)
               (triple
                  (oneof_list [ "C-GRID-21"; "C-GRID-11"; "C-COMP-1"; "C-COMP-4"; "C-BUTTON-1"; "C-SPACE-1" ])
                  (oneof_list [ "rule"; "words"; "sideways"; "fields"; "inset" ])
                  (oneof_list
                     [
                       "div > div > cds-button \"Deploy\" runs 5 px past its div.cds--sm:col-span-4 > div";
                       "cds-dropdown \"Gen\" and cds-dropdown \"Dialect\" overlap by 12 × 40 px";
                       "cds-select \"Team\" is 96 px wide, under 8 rem: the row should stack";
                       "slot > cds-tab > a.cds--tabs__nav-link runs from 111.3 px to -26.4 px short of the pane's right edge";
                       "cds-button \"Run\" has a native title \"Run\"";
                     ]))))
        (fun (width, filed) ->
          let json =
            `Assoc
              [
                ("viewport", `Assoc [ ("width", `Int width); ("height", `Int 720) ]);
                ("page", `Assoc [ ("width", `Int width); ("height", `Int 720) ]);
                ("states", `Assoc [ ("loading", `Int 0); ("errors", `Int 0); ("empty", `Int 0); ("emptied", `List []) ]);
                ("carbon", `List (List.map (fun (rule, kind, detail) -> `Assoc [ ("rule", `String rule); ("kind", `String kind); ("detail", `String detail) ]) filed));
              ]
          in
          let findings = List.filter (fun (finding : Design.Critique.finding) -> finding.check = Carbon) (Design.Critique.judge Design.Scale.carbon (Design.Critique.measured json)) in
          let has word text = match Str.search_forward (Str.regexp_string word) text 0 with _ -> true | exception Not_found -> false in
          let kind (rule, probe, detail) =
            match (rule, probe) with
            | "C-GRID-21", "words" -> Some (Design.Critique.Must_fix, "squeezed")
            | "C-GRID-21", _ when has " overlap by " detail -> Some (Must_fix, "overlap")
            | "C-GRID-21", _ when has "under 8 rem" detail -> Some (Must_fix, "8 rem")
            | "C-GRID-21", _ -> Some (Must_fix, "runs past")
            | "C-GRID-11", _ -> Some (Should_fix, "inset")
            | "C-COMP-1", _ -> Some (Should_fix, "size")
            | "C-COMP-4", _ -> Some (Should_fix, "tooltip")
            | _ -> None
          in
          let kinds = List.sort_uniq compare (List.filter_map kind filed) in
          (List.length findings = List.length kinds || Test.fail_reportf "%d findings for %d kinds" (List.length findings) (List.length kinds))
          && List.for_all
               (fun (severity, word) ->
                 List.exists (fun (finding : Design.Critique.finding) -> finding.severity = severity && has word finding.summary) findings
                 || Test.fail_reportf "no %s finding" word)
               kinds
          && List.for_all
               (fun (finding : Design.Critique.finding) ->
                 let said = Design.Critique.plain finding in
                 List.length finding.places <= 5
                 && List.for_all (fun place -> List.exists (fun (_, _, detail) -> detail = place) filed) finding.places
                 && has (Printf.sprintf "at %d px wide" width) said
                 && (not (List.exists (fun word -> has word said) [ "C-GRID"; "C-COMP"; "cds-"; " > "; "px past"; "overlap by"; "native title" ])
                    || Test.fail_reportf "the rulebook's words reach the person: %s" said))
               findings);
      Test.make ~name:"the design workflow applies to work whose words or files are visual, and only to that" ~count:(Pbt.count 300)
        ~print:Print.(pair string (list string))
        Gen.(
          pair
            (oneof_list [ "Fix the posts API crash"; "Redesign the settings page"; "Make the deploys widget prettier"; "Bump prisma"; "Add a dark-mode toggle" ])
            (list_size (int_range 0 3) (oneof_list [ "app/api/route.ts"; "app/page.tsx"; "styles/main.css"; "lib/db.ts"; "widgets/Deploys.elm" ])))
        (fun (task, touching) ->
          let visual_task = List.mem task [ "Redesign the settings page"; "Make the deploys widget prettier"; "Add a dark-mode toggle" ] in
          let visual_file = List.exists (fun path -> List.mem path [ "app/page.tsx"; "styles/main.css"; "widgets/Deploys.elm" ]) touching in
          Option.is_some (Design.Workflow.evidence ~task ~touching) = (visual_task || visual_file));
      Test.make ~name:"a message to the model shows each shot its markers name as an image, the rest as its words" ~count:(Pbt.count 200)
        ~print:printed
        Gen.(list_size (int_range 0 5) piece)
        (fun pieces ->
          let project = Filename.temp_dir "teaide-pbt-model" "" in
          let kept =
            List.filter_map (function Design.Shot.Shown id when String.length (Design.Shot.Id.to_string id) mod 2 = 0 -> Some id | _ -> None) pieces
          in
          List.iter
            (fun id ->
              let path = Design.Shot.path ~project id in
              ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname path ]));
              Out_channel.with_open_bin path (fun channel -> output_string channel "\x89PNG"))
            kept;
          let text = printed pieces in
          let shown = List.filter (function Design.Shot.Shown _ -> true | Words _ -> false) (Design.Shot.pieces text) in
          let blocks kind = function
            | Streaming.Block.Blocks items -> List.filter (fun item -> Yojson.Basic.Util.(member "type" item) = `String kind) (List.map Streaming.Block.to_json items)
            | Words _ -> []
          in
          let sent = Model.content ~project { Llm.role = User; parts = [ Text text ] } in
          ignore (Sys.command (Filename.quote_command "rm" [ "-rf"; project ]));
          Model.content ~project { Llm.role = Assistant; parts = [ Text text ] } = Words text
          &&
          match shown with
          | [] -> sent = Words text
          | _ :: _ ->
              List.length (blocks "image" sent) = List.length (List.filter (fun piece -> match piece with Design.Shot.Shown id -> List.mem id kept | Words _ -> false) shown)
              && List.length (blocks "image" sent) + List.length (List.filter (fun block -> String.starts_with ~prefix:"(the shot " (Yojson.Basic.Util.(to_string (member "text" block)))) (blocks "text" sent))
                 = List.length shown);
      Test.make ~name:"CSV records round-trip through print and parse" ~count:(Pbt.count 500) ~print:Print.(list (list string)) records (fun records ->
          match Design.Csv.parse (Design.Csv.print records) with
          | Ok parsed -> parsed = records
          | Error (`Csv _) -> Test.fail_report "the printed CSV was refused");
      Test.make ~name:"search ranks deterministically: best first, ties by row, the same for any order of the query's words"
        ~count:(Pbt.count 400) ~print:Print.(pair (pair (list string) (list (list string))) (list string))
        Gen.(pair corpus (list_size (int_range 0 5) (oneof_list words)))
        (fun (corpus, asked) ->
          let index = table corpus in
          let query = String.concat " " asked in
          let hits = Design.Search.rank index ~query ~limit:100 in
          let again = Design.Search.rank (table corpus) ~query:(String.concat " " (List.rev asked)) ~limit:100 in
          let rec ordered = function
            | (a : Design.Search.hit) :: (b :: _ as rest) -> (a.score > b.score || (a.score = b.score && a.row < b.row)) && ordered rest
            | [ _ ] | [] -> true
          in
          ordered hits
          && List.map (fun (hit : Design.Search.hit) -> (hit.row, hit.score)) hits = List.map (fun (hit : Design.Search.hit) -> (hit.row, hit.score)) again
          && List.for_all (fun (hit : Design.Search.hit) -> hit.score > 0.) hits);
      Test.make ~name:"a row is found exactly when it shares a searched word with the query, and every row is reachable"
        ~count:(Pbt.count 400) ~print:Print.(pair (pair (list string) (list (list string))) string)
        Gen.(pair corpus (oneof_list words))
        (fun ((header, rows), word) ->
          let index = table (header, rows) in
          let found = List.map (fun (hit : Design.Search.hit) -> hit.row) (Design.Search.rank index ~query:word ~limit:1000) in
          let expected =
            List.filter_map
              (fun (at, fields) -> if List.exists (fun field -> List.mem word (Design.Search.tokens field)) fields then Some (at + 1) else None)
              (List.mapi (fun at fields -> (at, fields)) rows)
          in
          List.sort compare found = expected
          && List.for_all
               (fun (at, fields) ->
                 Option.is_some (Design.Search.row index (at + 1))
                 && (Design.Search.tokens (String.concat " " fields) = []
                    || List.mem (at + 1)
                         (List.map (fun (hit : Design.Search.hit) -> hit.row) (Design.Search.rank index ~query:(String.concat " " fields) ~limit:1000))))
               (List.mapi (fun at fields -> (at, fields)) rows)
          && Design.Search.row index 0 = None
          && Design.Search.row index (List.length rows + 1) = None);
      Test.make ~name:"every row of the shipped data is reachable: by its number, and in the top ten for its own words" ~count:1 Gen.unit (fun () ->
          let search = Design.Search.open_ ~data in
          List.for_all
            (fun domain ->
              match Design.Search.table search domain with
              | Error (`Search _) -> Test.fail_reportf "%s did not load" (Design.Search.Domain.to_string domain)
              | Ok index ->
                  Design.Search.Table.rows index > 0
                  && List.for_all
                       (fun number ->
                         match Design.Search.row index number with
                         | None -> Test.fail_reportf "%s row %d is missing" (Design.Search.Domain.to_string domain) number
                         | Some hit ->
                             let query = String.concat " " (List.map snd hit.fields) in
                             let top = List.map (fun (found : Design.Search.hit) -> found.row) (Design.Search.rank index ~query ~limit:10) in
                             List.mem number top || Test.fail_reportf "%s row %d is not in the top ten for its own text" (Design.Search.Domain.to_string domain) number)
                       (List.init (Design.Search.Table.rows index) (fun at -> at + 1)))
            (List.filter_map
               (fun name -> Design.Search.Domain.of_string ~stack:None name)
               [ "style"; "palette"; "typography"; "ux"; "chart"; "product" ]
            @ List.filter_map (fun stack -> Design.Search.Domain.of_string ~stack:(Some stack) "stack") Design.Search.Domain.stacks));
      Test.make ~name:"a finding said to the person carries no CSS selector, and keeps its other words" ~count:(Pbt.count 300)
        ~print:Print.(pair string string)
        Gen.(
          pair
            (map (String.concat " > ")
               (list_size (int_range 1 4)
                  (map2 (fun tag classes -> tag ^ String.concat "" (List.map (fun name -> "." ^ name) classes))
                     (oneof_list [ "div"; "span"; "h2"; "button"; "td"; "section"; "" ])
                     (list_size (int_range 1 3) (oneof_list [ "cds--css-grid-column"; "cds--stack-vertical"; "cds--type-heading-compact-01"; "wb-row"; "x_y" ])))))
            (oneof_list [ "the widest, 107px, comes after"; "such as \"Add\", cut by"; "the closest is 4px from the left edge of" ]))
        (fun (selector, words) ->
          let said = Design.Critique.plain { check = Gaps; severity = Should_fix; summary = words ^ " " ^ selector ^ "; #fff on #000"; places = [ selector ] } in
          let tokens = String.split_on_char ' ' said in
          (not (List.exists (fun token -> String.contains token '>' || List.exists (fun name -> String.length token > 0 && (String.ends_with ~suffix:name token || String.starts_with ~prefix:"div." token)) [ "column"; "vertical"; "compact-01"; "wb-row"; "x_y" ]) tokens)
          || Test.fail_reportf "a selector is left: %s" said)
          && (String.starts_with ~prefix:("gaps: " ^ words ^ " ") said || Test.fail_reportf "the words are lost: %s" said)
          && (List.mem "#000" tokens && List.mem "#fff" tokens || Test.fail_reportf "a colour was taken for a selector: %s" said));
    ]
