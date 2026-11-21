open QCheck2

let key = Gen.oneof_list [ "left"; "right"; "bottom"; "main"; "review/files"; "é" ]
let layout = Gen.oneof_list [ "Code"; "Review"; "Screens"; "" ]
let tab = Gen.oneof_list [ "app/page.tsx"; "head:lib/db.ts"; "doc:review:d3"; "doc:widget:Overview"; "src/é.ml" ]

let change =
  Gen.(
    oneof
      [
        map2
          (fun split sizes -> Protocol.Layout_resized { split; sizes = List.map (fun (pane, size) : Protocol.pane_size -> { pane; size }) sizes })
          key
          (list_size (int_range 0 4) (pair key (int_range 0 2000)));
        map2 (fun pane fold -> Protocol.Layout_folded { pane; fold }) key (oneof_list [ Protocol.Pane_open; Pane_shut ]);
        map2 (fun host item -> Protocol.Layout_picked { host; item }) key key;
        map3 (fun review file mark -> Protocol.Layout_marked { review; file; mark }) key tab (oneof_list [ Protocol.File_viewed; File_unviewed ]);
        map2
          (fun groups focused ->
            Protocol.Layout_arranged
              { groups = List.map (fun (tabs, active) : Protocol.tab_group -> { tabs; active }) groups; focused })
          (list_size (int_range 0 3) (pair (list_size (int_range 0 4) tab) tab))
          (int_range (-1) 4);
      ])

let commit = Gen.(triple (oneof_list [ "v1"; "v2" ]) layout change)
let event seq (viewer, layout, change) : Protocol.event = { seq; ts = float_of_int seq; session = Session_id "s"; body = Layout_committed { viewer; layout; change } }
let arranged commits = List.fold_left (fun t (_, layout, change) -> Layout.Arrangement.apply ~layout change t) Layout.Arrangement.empty commits
let print = Print.list (fun (viewer, layout, change) -> viewer ^ "/" ^ layout ^ ": " ^ Yojson.Safe.to_string (Protocol.layout_change_to_json change))
let named field key items = List.find_opt (fun item -> Yojson.Safe.Util.member field item = `String key) (match items with `List items -> items | _ -> [])
let read t = Yojson.Safe.Util.member "layouts" (Layout.Arrangement.json t)

let () =
  Pbt.run
    [
      Test.make ~name:"an arrangement reads back from its JSON as itself" ~count:(Pbt.count 1000) ~print
        Gen.(list_size (int_range 0 30) commit)
        (fun commits ->
          let t = arranged commits in
          match Layout.Arrangement.of_json (Yojson.Safe.from_string (Yojson.Safe.to_string (Layout.Arrangement.json t))) with
          | Ok back -> Layout.Arrangement.equal back t
          | Error (`Arrangement (Malformed what)) -> Test.fail_reportf "did not read back: %s" what);
      Test.make ~name:"a viewer's arrangement is the fold of their commits only, in log order" ~count:(Pbt.count 1000) ~print
        Gen.(list_size (int_range 0 30) commit)
        (fun commits ->
          let events = List.mapi event commits in
          Layout.Arrangement.equal
            (Layout.Arrangement.fold ~viewer:"v1" events)
            (arranged (List.filter (fun (viewer, _, _) -> viewer = "v1") commits)));
      Test.make ~name:"the last commit of a key wins, and keys it does not name keep their values" ~count:(Pbt.count 1000)
        ~print:Print.(pair (fun commits -> print commits) (fun (_, layout, change) -> print [ ("v1", layout, change) ]))
        Gen.(pair (list_size (int_range 0 20) commit) commit)
        (fun (commits, (_, layout, change)) ->
          let before = read (arranged commits) and after = read (Layout.Arrangement.apply ~layout change (arranged commits)) in
          let at layouts layout part = Option.fold ~none:(`List []) ~some:(Yojson.Safe.Util.member part) (named "name" layout layouts) in
          let same part = Yojson.Safe.equal (at before layout part) (at after layout part) in
          let other_layouts_kept =
            List.for_all
              (fun name -> name = layout || Option.equal Yojson.Safe.equal (named "name" name before) (named "name" name after))
              [ "Code"; "Review"; "Screens"; "" ]
          in
          other_layouts_kept
          &&
          match change with
          | Layout_resized { split; sizes } ->
              same "shown" && same "picks" && same "marks"
              && List.for_all
                   (fun (size : Protocol.pane_size) ->
                     Option.map (Yojson.Safe.Util.member "size")
                       (Option.bind (named "split" split (at after layout "sizes")) (fun found -> named "pane" size.pane (Yojson.Safe.Util.member "panes" found)))
                     = Some (`Int (List.fold_left (fun last (other : Protocol.pane_size) -> if other.pane = size.pane then other.size else last) 0 sizes)))
                   sizes
          | Layout_folded { pane; fold } ->
              same "sizes" && same "picks" && same "marks"
              && Option.map (Yojson.Safe.Util.member "fold") (named "pane" pane (at after layout "shown")) = Some (`String (match fold with Pane_open -> "open" | Pane_shut -> "shut"))
          | Layout_picked { host; item } ->
              same "sizes" && same "shown" && same "marks" && Option.map (Yojson.Safe.Util.member "item") (named "host" host (at after layout "picks")) = Some (`String item)
          | Layout_marked { review; file; mark } ->
              same "sizes" && same "shown" && same "picks"
              &&
              let files = Option.fold ~none:`Null ~some:(Yojson.Safe.Util.member "files") (named "review" review (at after layout "marks")) in
              let listed = match files with `List files -> List.mem (`String file) files | _ -> false in
              (match mark with File_viewed -> listed | File_unviewed -> not listed)
          | Layout_arranged _ -> Yojson.Safe.equal before after);
      Test.make ~name:"the documents keep every tab once per group, the shown tab among them, and a focused group that exists"
        ~count:(Pbt.count 1000) ~print
        Gen.(list_size (int_range 0 20) commit)
        (fun commits ->
          match Yojson.Safe.Util.member "documents" (Layout.Arrangement.json (arranged commits)) with
          | `Null -> true
          | documents ->
              let groups = Yojson.Safe.Util.(to_list (member "groups" documents)) in
              let focused = Yojson.Safe.Util.(to_int (member "focused" documents)) in
              (groups = [] || (focused >= 0 && focused < List.length groups))
              && List.for_all
                   (fun group ->
                     let tabs = Yojson.Safe.Util.(to_list (member "tabs" group)) in
                     tabs <> [] && List.mem (Yojson.Safe.Util.member "active" group) tabs && List.length (List.sort_uniq compare tabs) = List.length tabs)
                   groups);
    ]
