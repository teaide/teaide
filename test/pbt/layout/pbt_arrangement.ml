open QCheck2

let key = Gen.oneof_list [ "left"; "right"; "bottom"; "left/0"; "review/files"; "é" ]
let view = Gen.oneof_list [ "explorer"; "search"; "terminal"; "agent"; "é \"quoted\"" ]
let layout = Gen.oneof_list [ "Code"; "Review"; "Screens"; "" ]
let tab = Gen.oneof_list [ "app/page.tsx"; "head:lib/db.ts"; "doc:review:d3"; "doc:widget:Overview"; "src/é.ml" ]
let pane = Gen.oneof_list [ Protocol.Left_pane; Right_pane; Bottom_pane; Editors_pane ]

let place =
  Gen.(
    oneof
      [
        map2 (fun stack index -> Protocol.Placed_in_stack { stack; index }) key (int_range (-2) 6);
        map4 (fun x y width height -> Protocol.Placed_floating { x; y; width; height }) (int_range 0 900) (int_range 0 700) (int_range (-5) 900) (int_range (-5) 700);
      ])

let tiled =
  Gen.(
    map2
      (fun spaces current -> Protocol.Layout_tiled { spaces; current })
      (list_size (int_range 0 11)
         (map3
            (fun (space, tiler, axis) (zoom, tiles) focus : Protocol.tile_space -> { space; tiler; axis; zoom; tiles; focus })
            (triple (int_range (-1) 11) (oneof_list [ Protocol.Tiled_dwindle; Tiled_master; Tiled_even ]) (oneof_list [ Protocol.Tiles_across; Tiles_down ]))
            (pair (oneof_list [ Protocol.Tiles_laid; Tiles_monocle ]) (list_size (int_range 0 5) (oneof [ view; tab ])))
            (int_range (-2) 6)))
      (int_range (-2) 12))

let start =
  Gen.(
    map
      (fun groups -> Protocol.Layout_start { groups })
      (list_size (int_range 0 4)
         (map2
            (fun name tiles : Protocol.start_group -> { name; tiles })
            (oneof_list [ "Agents"; "Work"; ""; "é \"quoted\"" ])
            (list_size (int_range 0 5)
               (map2
                  (fun key size : Protocol.start_tile -> { key; size })
                  (oneof_list [ "view:agent"; "view:explorer"; "doc:src/a.ts"; "agent:g3"; "thread:t1"; "command:git.commit"; "integration:github" ])
                  (oneof_list [ Protocol.Tile_small; Tile_medium; Tile_wide; Tile_large ]))))))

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
        map2 (fun view place -> Protocol.Layout_placed { view; place }) view place;
        map (fun view -> Protocol.Layout_unplaced { view }) view;
        map (fun pane -> Protocol.Layout_maximized { pane }) pane;
        return Protocol.Layout_restored;
        return Protocol.Layout_reset;
        tiled;
        start;
        map2
          (fun groups focused ->
            Protocol.Layout_arranged { groups = List.map (fun (tabs, active) : Protocol.tab_group -> { tabs; active }) groups; focused })
          (list_size (int_range 0 3) (pair (list_size (int_range 0 4) tab) tab))
          (int_range (-1) 4);
      ])

let viewer =
  Gen.(
    map3
      (fun person device form : Layout.Store.viewer -> { person = Protocol.Person_id person; device; form })
      (oneof_list [ "owner"; "guest" ])
      (oneof_list [ "v1"; "v2"; "phone-1" ])
      (oneof_list [ Protocol.Desktop_form; Tablet_form; Phone_form ]))

let viewers =
  List.concat_map
    (fun person ->
      List.concat_map
        (fun device -> List.map (fun form : Layout.Store.viewer -> { person = Protocol.Person_id person; device; form }) [ Protocol.Desktop_form; Tablet_form; Phone_form ])
        [ "v1"; "v2"; "phone-1" ])
    [ "owner"; "guest" ]

(** One gesture, or the store compacting itself between gestures. *)
type step = Gesture of Layout.Store.viewer * string * Protocol.layout_change list | Compaction

let steps = Gen.(list_size (int_range 0 30) (oneof_weighted [ (6, map3 (fun viewer layout changes -> Gesture (viewer, layout, changes)) viewer layout (list_size (int_range 1 3) change)); (1, return Compaction) ]))
let named ({ person = Protocol.Person_id person; device; form } : Layout.Store.viewer) = Printf.sprintf "%s/%s/%s" person device (Yojson.Safe.to_string (Protocol.device_form_to_json form))

let print =
  Print.list (function
    | Compaction -> "compaction"
    | Gesture (viewer, layout, changes) -> Printf.sprintf "%s %s: %s" (named viewer) layout (String.concat ", " (List.map (fun change -> Yojson.Safe.to_string (Protocol.layout_change_to_json change)) changes)))

let scratch = Filename.temp_dir "teaide-layout-" ""
let () = at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote scratch)))

let fresh () =
  let dir = Filename.temp_dir ~temp_dir:scratch "store-" "" in
  match Log.open_ ~dir with Ok log -> (dir, log) | Error _ -> failwith "the log did not open"

let session = Protocol.Session_id "s"
let owner = Protocol.Person_id "owner"
let ran store steps = List.iter (function Gesture (viewer, layout, changes) -> Layout.Store.commit store viewer ~by:0 ~layout changes | Compaction -> ignore (Layout.Store.compact store)) steps

let reference steps (viewer : Layout.Store.viewer) =
  let sheets, documents =
    List.fold_left
      (fun (sheets, documents) step ->
        match step with
        | Compaction -> (sheets, documents)
        | Gesture (by, layout, changes) ->
            List.fold_left
              (fun (sheets, documents) change ->
                match Layout.Arrangement.route ~layout change with
                | Layout.Arrangement.Sheets change when by.person = viewer.person && by.form = viewer.form -> (change sheets, documents)
                | Layout.Arrangement.Documents found when by.person = viewer.person && by.device = viewer.device -> (sheets, Some found)
                | Layout.Arrangement.Sheets _ | Layout.Arrangement.Documents _ -> (sheets, documents))
              (sheets, documents) changes)
      (Layout.Arrangement.no_sheets, None) steps
  in
  Layout.Arrangement.loaded sheets documents

let parts = function Protocol.Arrangement_loaded { sheets; documents } -> (sheets, documents) | _ -> ([], None)
let sheet name reply = List.find_opt (fun (sheet : Protocol.layout_sheet) -> sheet.name = name) (fst (parts reply))

let () =
  Pbt.run
    [
      Test.make ~name:"a viewer's arrangement is the fold of the commits of their person on their form (sheets) and their device (documents)"
        ~count:(Pbt.count 300) ~print steps (fun steps ->
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          List.for_all (fun viewer -> Layout.Store.arrangement store viewer = reference steps viewer) viewers);
      Test.make ~name:"compaction preserves the fold: a store reopened from its snapshot and the log's tail reads what it held"
        ~count:(Pbt.count 200) ~print:Print.(pair print print) Gen.(pair steps steps) (fun (first, second) ->
          let dir, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir in
          ran store first;
          ignore (Layout.Store.compact store);
          ran store second;
          let reopened = Layout.Store.open_ log ~session ~owner ~dir in
          let again = Layout.Store.open_ log ~session ~owner ~dir in
          List.for_all
            (fun viewer ->
              let held = Layout.Store.arrangement store viewer in
              held = Layout.Store.arrangement reopened viewer && held = Layout.Store.arrangement again viewer && held = reference (first @ second) viewer)
            viewers);
      Test.make ~name:"a snapshot newer than the log is not trusted: the store folds the whole log" ~count:(Pbt.count 100) ~print steps (fun steps ->
          let dir, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir in
          ran store steps;
          ignore (Layout.Store.compact store);
          let _, other = fresh () in
          let elsewhere = Layout.Store.open_ other ~session ~owner ~dir in
          List.for_all (fun viewer -> Layout.Store.arrangement elsewhere viewer = Layout.Arrangement.loaded Layout.Arrangement.no_sheets None) viewers);
      Test.make ~name:"keys never leak: a gesture changes the sheets of its person on its form and the documents of its device, nobody else's"
        ~count:(Pbt.count 300)
        ~print:Print.(pair print (fun (viewer, layout, changes) -> print [ Gesture (viewer, layout, changes) ]))
        Gen.(pair steps (triple viewer layout (list_size (int_range 1 3) change)))
        (fun (steps, (by, layout, changes)) ->
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          let before = List.map (fun viewer -> parts (Layout.Store.arrangement store viewer)) viewers in
          Layout.Store.commit store by ~by:0 ~layout changes;
          List.for_all2
            (fun (viewer : Layout.Store.viewer) (sheets, documents) ->
              let sheets_after, documents_after = parts (Layout.Store.arrangement store viewer) in
              (sheets = sheets_after || (viewer.person = by.person && viewer.form = by.form))
              && (documents = documents_after || (viewer.person = by.person && viewer.device = by.device)))
            viewers before);
      Test.make ~name:"maximize then restore gives back the sheet restored, and maximize marks the pane" ~count:(Pbt.count 500)
        ~print:Print.(pair print (fun _ -> "pane"))
        Gen.(pair steps pane)
        (fun (steps, pane) ->
          let viewer : Layout.Store.viewer = { person = owner; device = "v1"; form = Desktop_form } in
          let store layouts =
            let _, log = fresh () in
            let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
            ran store (List.map (function Gesture (_, layout, changes) -> Gesture (viewer, layout, changes) | Compaction -> Compaction) steps);
            List.iter (fun changes -> Layout.Store.commit store viewer ~by:0 ~layout:"Code" changes) layouts;
            Layout.Store.arrangement store viewer
          in
          let restored = store [ [ Protocol.Layout_restored ] ] in
          store [ [ Protocol.Layout_maximized { pane } ]; [ Protocol.Layout_restored ] ] = restored
          && store [ [ Protocol.Layout_maximized { pane }; Protocol.Layout_restored ] ] = restored
          && Option.map (fun (sheet : Protocol.layout_sheet) -> sheet.maximized) (sheet "Code" (store [ [ Protocol.Layout_maximized { pane } ] ])) = Some (Some pane));
      Test.make ~name:"reset drops the layout's sizes, docks, picks, placements, zoom, tiling and start screen and keeps its review marks and every other layout"
        ~count:(Pbt.count 500) ~print:Print.(pair print (fun layout -> layout)) Gen.(pair steps layout) (fun (steps, layout) ->
          let viewer : Layout.Store.viewer = { person = owner; device = "v1"; form = Desktop_form } in
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store (List.map (function Gesture (_, layout, changes) -> Gesture (viewer, layout, changes) | Compaction -> Compaction) steps);
          let before = Layout.Store.arrangement store viewer in
          Layout.Store.commit store viewer ~by:0 ~layout [ Protocol.Layout_reset ];
          let after = Layout.Store.arrangement store viewer in
          List.for_all (fun (other : Protocol.layout_sheet) -> other.name = layout || sheet other.name after = Some other) (fst (parts before))
          && Option.fold ~none:true
               ~some:(fun (reset : Protocol.layout_sheet) ->
                 reset.sizes = [] && reset.shown = [] && reset.picks = [] && reset.placed = [] && reset.maximized = None && reset.tiled = None && reset.start = None
                 && reset.marks = Option.fold ~none:[] ~some:(fun (kept : Protocol.layout_sheet) -> kept.marks) (sheet layout before))
               (sheet layout after));
      Test.make ~name:"a tiled centre keeps the latest tiling, each workspace once within 1 to 9, every tile on one workspace once, the focus among its tiles"
        ~count:(Pbt.count 500) ~print Gen.(list_size (int_range 1 12) (map2 (fun layout changes -> Gesture ({ person = owner; device = "v1"; form = Desktop_form }, layout, changes)) (return "Tiles") (list_size (int_range 1 3) (oneof [ tiled; change ]))))
        (fun steps ->
          let viewer : Layout.Store.viewer = { person = owner; device = "v1"; form = Desktop_form } in
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          let latest =
            List.fold_left
              (fun found step ->
                match step with
                | Gesture (_, _, changes) -> List.fold_left (fun found change -> match change with Protocol.Layout_tiled _ -> Some change | Protocol.Layout_reset -> None | _ -> found) found changes
                | Compaction -> found)
              None steps
          in
          match (latest, Option.bind (sheet "Tiles" (Layout.Store.arrangement store viewer)) (fun (sheet : Protocol.layout_sheet) -> sheet.tiled)) with
          | None, None -> true
          | Some (Protocol.Layout_tiled { spaces = given; current }), Some kept ->
              let tiles = List.concat_map (fun (space : Protocol.tile_space) -> space.tiles) kept.spaces in
              let numbers = List.map (fun (space : Protocol.tile_space) -> space.space) kept.spaces in
              kept.current = max 1 (min 9 current)
              && List.for_all (fun number -> number >= 1 && number <= 9) numbers
              && List.length numbers = List.length (List.sort_uniq compare numbers)
              && List.length tiles = List.length (List.sort_uniq compare tiles)
              && List.for_all (fun (space : Protocol.tile_space) -> space.tiles = [] || (space.focus >= 0 && space.focus < List.length space.tiles)) kept.spaces
              && List.for_all (fun tile -> List.exists (fun (space : Protocol.tile_space) -> List.mem tile space.tiles) given) tiles
          | _ -> false);
      Test.make
        ~name:"a start screen keeps the latest groups sent: no group empty, every key once across them, the tiles the first occurrence of each key in order"
        ~count:(Pbt.count 500) ~print
        Gen.(list_size (int_range 1 12) (map (fun changes -> Gesture ({ person = owner; device = "v1"; form = Desktop_form }, "Start", changes)) (list_size (int_range 1 3) (oneof [ start; start; change ]))))
        (fun steps ->
          let viewer : Layout.Store.viewer = { person = owner; device = "v1"; form = Desktop_form } in
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          let latest =
            List.fold_left
              (fun found step ->
                match step with
                | Gesture (_, _, changes) ->
                    List.fold_left (fun found change -> match change with Protocol.Layout_start { groups } -> Some groups | Protocol.Layout_reset -> None | _ -> found) found changes
                | Compaction -> found)
              None steps
          in
          match (latest, Option.bind (sheet "Start" (Layout.Store.arrangement store viewer)) (fun (sheet : Protocol.layout_sheet) -> sheet.start)) with
          | None, None -> true
          | Some given, Some kept ->
              let tiles groups = List.concat_map (fun (group : Protocol.start_group) -> group.tiles) groups in
              let keys = List.map (fun (tile : Protocol.start_tile) -> tile.key) (tiles kept.groups) in
              let first =
                List.rev
                  (List.fold_left
                     (fun found (tile : Protocol.start_tile) -> if List.exists (fun (other : Protocol.start_tile) -> other.key = tile.key) found then found else tile :: found)
                     [] (tiles given))
              in
              List.for_all (fun (group : Protocol.start_group) -> group.tiles <> []) kept.groups
              && List.length keys = List.length (List.sort_uniq compare keys)
              && tiles kept.groups = first
              && List.for_all (fun (group : Protocol.start_group) -> List.exists (fun (sent : Protocol.start_group) -> sent.name = group.name && List.for_all (fun tile -> List.mem tile sent.tiles) group.tiles) given) kept.groups
          | _ -> false);
      Test.make ~name:"a view is placed once: its latest placement wins, unplacing drops it, and floating sizes stay positive" ~count:(Pbt.count 500)
        ~print Gen.(list_size (int_range 1 20) (map3 (fun viewer layout changes -> Gesture (viewer, layout, changes)) viewer (return "Code") (list_size (int_range 1 3) change)))
        (fun steps ->
          let viewer : Layout.Store.viewer = { person = owner; device = "v1"; form = Desktop_form } in
          let steps = List.map (function Gesture (_, layout, changes) -> Gesture (viewer, layout, changes) | Compaction -> Compaction) steps in
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          let placed = Option.fold ~none:[] ~some:(fun (sheet : Protocol.layout_sheet) -> sheet.placed) (sheet "Code" (Layout.Store.arrangement store viewer)) in
          let last view =
            List.fold_left
              (fun found step ->
                match step with
                | Compaction -> found
                | Gesture (_, _, changes) ->
                    List.fold_left
                      (fun found change ->
                        match change with
                        | Protocol.Layout_placed { view = placed; place } when placed = view -> `Placed place
                        | Protocol.Layout_unplaced { view = placed } when placed = view -> `Unplaced
                        | Protocol.Layout_reset -> `Unplaced
                        | _ -> found)
                      found changes)
              `Unplaced steps
          in
          List.length (List.sort_uniq compare (List.map (fun (place : Protocol.view_place) -> place.view) placed)) = List.length placed
          && List.for_all
               (fun (place : Protocol.view_place) ->
                 match (place.place, last place.view) with
                 | Placed_floating { width; height; _ }, `Placed (Placed_floating _) -> width >= 1 && height >= 1
                 | Placed_in_stack { stack; index }, `Placed (Placed_in_stack wanted) -> stack = wanted.stack && index = max 0 wanted.index
                 | _ -> false)
               placed
          && List.for_all (fun view -> match last view with `Unplaced -> not (List.exists (fun (place : Protocol.view_place) -> place.view = view) placed) | `Placed _ -> true) [ "explorer"; "search"; "terminal"; "agent"; "é \"quoted\"" ]);
      Test.make ~name:"the documents keep every tab once per group, the shown tab among them, and a focused group that exists" ~count:(Pbt.count 500)
        ~print steps (fun steps ->
          let _, log = fresh () in
          let store = Layout.Store.open_ log ~session ~owner ~dir:(fst (fresh ())) in
          ran store steps;
          List.for_all
            (fun viewer ->
              match snd (parts (Layout.Store.arrangement store viewer)) with
              | None -> true
              | Some { groups; focused } ->
                  (groups = [] || (focused >= 0 && focused < List.length groups))
                  && List.for_all (fun (group : Protocol.tab_group) -> group.tabs <> [] && List.mem group.active group.tabs && List.length (List.sort_uniq compare group.tabs) = List.length group.tabs) groups)
            viewers);
      Test.make ~name:"commits logged before arrangements had a person fold as the owner's on a desktop" ~count:(Pbt.count 200)
        ~print:Print.(list (fun (viewer, _, _) -> viewer))
        Gen.(list_size (int_range 0 20) (triple (oneof_list [ "v1"; "v2" ]) layout change))
        (fun commits ->
          let dir, log = fresh () in
          List.iter (fun (viewer, layout, change) -> ignore (Log.append log ~session (Layout_committed { viewer; layout; change }))) commits;
          let store = Layout.Store.open_ log ~session ~owner ~dir in
          List.for_all
            (fun viewer ->
              Layout.Store.arrangement store viewer
              = reference (List.map (fun (device, layout, change) -> Gesture ({ person = owner; device; form = Desktop_form }, layout, [ change ])) commits) viewer)
            viewers);
          Test.make ~name:"restoring takes the sheets back to how they were before any later changes, a pick made since standing empty"
        ~count:(Pbt.count 500)
        Gen.(pair (list_size (int_range 0 12) (pair layout change)) (list_size (int_range 1 12) (pair layout change)))
        (fun (earlier, later) ->
          let sheet_changes = List.filter (fun (_, change) -> match change with Protocol.Layout_arranged _ -> false | _ -> true) in
          let folded sheets changes =
            List.fold_left
              (fun sheets (layout, change) -> match Layout.Arrangement.route ~layout change with Sheets edit -> edit sheets | Documents _ -> sheets)
              sheets changes
          in
          let normal sheets =
            let open Yojson.Safe.Util in
            List.filter_map
              (fun sheet ->
                let kept key keep = `List (List.filter keep (to_list (member key sheet))) in
                let picks = kept "picks" (fun pick -> member "item" pick <> `String "") in
                let marks = kept "marks" (fun marks -> to_list (member "files" marks) <> []) in
                let lists = [ member "sizes" sheet; member "shown" sheet; picks; marks; member "placed" sheet ] in
                match (List.for_all (fun list -> list = `List []) lists, member "maximized" sheet, member "tiled" sheet, member "start" sheet) with
                | true, `Null, `Null, `Null -> None
                | _ -> Some (`Assoc [ ("name", member "name" sheet); ("lists", `List lists); ("maximized", member "maximized" sheet); ("tiled", member "tiled" sheet); ("start", member "start" sheet) ]))
              (to_list (Layout.Arrangement.sheets_json sheets))
          in
          let before = folded Layout.Arrangement.no_sheets (sheet_changes earlier) in
          let after = folded before (sheet_changes later) in
          let restored = folded after (List.concat_map (fun (layout, changes) -> List.map (fun change -> (layout, change)) changes) (Layout.Arrangement.restoring ~before ~after)) in
          normal restored = normal before || Test.fail_reportf "%s\nvs\n%s" (Yojson.Safe.to_string (`List (normal restored))) (Yojson.Safe.to_string (`List (normal before))));
      Test.make ~name:"the model's arrangement reads back as the operations it wrote, a dock given as a word"
        ~count:(Pbt.count 500)
        Gen.(
          list_size (int_range 1 5)
            (let side = oneof_list Protocol.[ Left_dock; Right_dock; Bottom_dock; Code_dock ] in
             let name = oneof_list [ "Code"; "Diff"; "Отладка"; "Review desk" ] in
             oneof
               [
                 map3 (fun view dock layout -> Protocol.Place_view { view; dock; layout }) view side (option name);
                 map2 (fun dock layout -> Protocol.Show_dock { dock; layout }) side (option name);
                 map2 (fun dock layout -> Protocol.Hide_dock { dock; layout }) side (option name);
                 map (fun layout -> Protocol.Switch_layout { layout }) name;
                 map2 (fun name from -> Protocol.Save_layout { name; from }) name (option name);
                 map (fun name -> Protocol.Delete_layout { name }) name;
                 return Protocol.List_layouts;
                 map (fun pack -> Protocol.Switch_workspace { pack }) (oneof_list [ "classic-ide"; "tiled"; "tiles" ]);
               ]))
        (fun ops ->
          let written =
            List.map
              (fun op ->
                match Protocol.arrangement_op_to_json op with
                | `Assoc fields ->
                    `Assoc (List.map (function "tag", tag -> ("op", tag) | "dock", dock -> ("dock", Yojson.Safe.Util.member "tag" dock) | other -> other) fields)
                | other -> other)
              ops
          in
          let answer = "Done.\n\n```json\n" ^ Yojson.Safe.to_string (`Assoc [ ("say", `String "Done."); ("ops", `List written) ]) ^ "\n```" in
          match Layout.Arranging.read answer with Ok { ops = read; said } -> read = ops && said = "Done." | Error _ -> false);
      Test.make ~name:"a saved layout is the person's, shown, and made from the layout it came from; deleting it shows that layout again"
        ~count:(Pbt.count 300)
        Gen.(triple (oneof_list [ "Code"; "Diff"; "Agents" ]) (oneof_list [ "Отладка"; "Focus" ]) (list_size (int_range 0 6) (pair layout change)))
        (fun (shown, name, earlier) ->
          let earlier = List.filter (fun (layout, change) -> match (layout, change) with "", _ -> false | _, Protocol.Layout_arranged _ -> false | _ -> true) earlier in
          let folded sheets groups =
            List.fold_left
              (fun sheets (layout, changes) ->
                List.fold_left (fun sheets change -> match Layout.Arrangement.route ~layout change with Sheets edit -> edit sheets | Documents _ -> sheets) sheets changes)
              sheets groups
          in
          let start = folded Layout.Arrangement.no_sheets ((("", [ Protocol.Layout_picked { host = "layout"; item = shown } ])) :: List.map (fun (layout, change) -> (layout, [ change ])) earlier) in
          let saved = folded start (Layout.Arranging.changes start ~fallback:"Agents" [ Save_layout { name; from = None } ]) in
          let deleted = folded saved (Layout.Arranging.changes saved ~fallback:"Agents" [ Delete_layout { name } ]) in
          Layout.Arranging.current saved = Some name
          && Layout.Arranging.named saved = [ (name, shown) ]
          && Layout.Arrangement.rebuilt saved ~layout:name = Layout.Arrangement.rebuilt start ~layout:shown
          && Layout.Arranging.named deleted = []
          && Layout.Arranging.current deleted = Some shown);
          Test.make ~name:"a panel named by the catalogue is summoned, dismissed or moved by its name alone, with no model"
        ~count:(Pbt.count 500)
        Gen.(
          let entries = Layout.Summoning.catalogue ~widgets:[ "SentryIssues"; "Snake" ] in
          quad (oneof_list entries) (oneof_list [ `Show; `Show_at; `Hide; `Move ]) (int_range 0 10) (pair (list_size (int_range 0 2) (oneof_list [ "the"; "please"; "panel" ])) (oneof_list [ ("left", [ "on"; "the"; "left" ]); ("right", [ "on"; "the"; "right" ]); ("bottom", [ "at"; "the"; "bottom" ]); ("bottom", [ "below" ]); ("right", [ "beside" ]); ("right", [ "справа" ]) ])))
        (fun ((entry : Layout.Summoning.entry), verb, at, (fillers, side)) ->
          let name = List.nth entry.names (at mod List.length entry.names) in
          let said =
            match verb with
            | `Show -> String.concat " " ([ "show" ] @ fillers @ [ name ])
            | `Show_at -> String.concat " " ([ "show" ] @ fillers @ [ name ] @ snd side)
            | `Hide -> String.concat " " ([ "hide" ] @ fillers @ [ name ])
            | `Move -> String.concat " " ([ "put" ] @ fillers @ [ name ] @ snd side)
          in
          let wanted : Protocol.dock_side = match fst side with "left" -> Code_dock | "right" -> Right_dock | _ -> Bottom_dock in
          match (verb, Layout.Summoning.read (Layout.Summoning.catalogue ~widgets:[ "SentryIssues"; "Snake" ]) ~last:None said) with
          | `Show, Some { ops = [ Place_view { view; dock; _ } ]; _ } -> view = entry.view && dock = entry.dock
          | `Show_at, Some { ops = [ Place_view { view; dock; _ } ]; _ } -> view = entry.view && dock = wanted
          | `Hide, Some { ops = [ Hide_dock { dock; _ } ]; _ } -> dock = entry.dock
          | `Move, Some { ops = [ Place_view { view; dock; _ } ]; _ } -> view = entry.view && dock = wanted
          | _, found -> Test.fail_reportf "%s read as %s" said (match found with None -> "nothing" | Some { said; _ } -> said));
      Test.make ~name:"“hide it” and “put it on the left” name the panel summoned last, and nothing without one; work for agents is never a summoning"
        ~count:(Pbt.count 300)
        Gen.(pair (oneof_list [ "explorer"; "terminal"; "widget:Snake"; "test-runs" ]) (oneof_list [ "fix the bug in lib/sql.ml"; "add a test for unique_by"; "show me why the build fails"; "open a pull request for this"; "make a widget that shows the tests" ]))
        (fun (view, work) ->
          let entries = Layout.Summoning.catalogue ~widgets:[ "Snake" ] in
          let dock = (List.find (fun (entry : Layout.Summoning.entry) -> entry.view = view) entries).dock in
          (match Layout.Summoning.read entries ~last:(Some view) "hide it" with Some { ops = [ Hide_dock { dock = hidden; _ } ]; _ } -> hidden = dock | _ -> false)
          && (match Layout.Summoning.read entries ~last:(Some view) "put it on the left" with Some { ops = [ Place_view { view = placed; dock = Code_dock; _ } ]; _ } -> placed = view | _ -> false)
          && Layout.Summoning.read entries ~last:None "hide it" = None
          && (match Layout.Summoning.read (Layout.Summoning.catalogue ~widgets:[ "SentryIssues" ]) ~last:None "activate the Sentry panel" with
             | Some { ops = [ Place_view { view = "widget:SentryIssues"; _ } ]; _ } -> true
             | _ -> false)
          && (match Layout.Summoning.read entries ~last:None "Show the test runs at the bottom" with
             | Some { ops = [ Place_view { view = "test-runs"; dock = Bottom_dock; _ } ]; _ } -> true
             | _ -> false)
          && Layout.Summoning.read entries ~last:None "show test" = None
          && Layout.Summoning.read entries ~last:(Some view) work = None);
    ]
