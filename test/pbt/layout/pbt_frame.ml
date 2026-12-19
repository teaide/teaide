open QCheck2

let text = Gen.(oneof_weighted [ (4, oneof_list [ "explorer"; "search"; "terminal"; "app/page.tsx"; "Code" ]); (1, Pbt.utf8); (1, oneof_list [ "a \"quoted\" \\ name"; "tab\there"; "line\nbreak"; "\001bell" ]) ])

let grid =
  Gen.(
    sized_size (int_range 0 3)
    @@ fix (fun grid depth ->
           let stack = map3 (fun before shown after -> Layout.Frame.Stack (before, shown, after)) (list_size (int_range 0 2) text) text (list_size (int_range 0 2) text) in
           if depth = 0 then stack
           else
             let part = pair (int_range 1 9) (grid (depth - 1)) in
             oneof
               [
                 stack;
                 map4
                   (fun axis first second rest -> Layout.Frame.Split (axis, first, second, rest))
                   (oneof_list [ Layout.Frame.Across; Down ])
                   part part
                   (list_size (int_range 0 2) part);
               ]))

let dock = Gen.(map3 (fun grid size shown -> { Layout.Frame.grid; size; shown }) (option grid) (int_range 0 900) (oneof_list [ Layout.Frame.Shown; Hidden ]))

let reference =
  Gen.(
    oneof
      [
        map (fun path -> Layout.Frame.File path) text;
        map2 (fun path line -> Layout.Frame.Line (path, line)) text (int_range 1 400);
        map (fun diff -> Layout.Frame.Review diff) text;
        map (fun name -> Layout.Frame.Hosted name) text;
        oneof_list [ Layout.Frame.Agents_board; Gallery; Projects; Store; Newest_review ];
      ])

let space =
  Gen.(
    map4
      (fun name tiling tiles takes -> { Layout.Frame.name; tiling; tiles; takes })
      text
      (map3
         (fun zoomed tiler axis -> if zoomed then Layout.Frame.Monocle (tiler, axis) else Layout.Frame.Tiled (tiler, axis))
         bool
         (oneof_list [ Layout.Frame.Dwindle; Master; Even ])
         (oneof_list [ Layout.Frame.Across; Down ]))
      (list_size (int_range 0 4) (oneof [ map (fun view -> Layout.Frame.View_tile view) text; map (fun ref_ -> Layout.Frame.Document_tile ref_) reference ]))
      (list_size (int_range 0 3) (oneof_list [ Layout.Frame.Files; Reviews; Screens; Places ])))

let pin =
  Gen.(
    oneof
      [
        map (fun view -> Layout.Frame.View_pin view) text;
        map (fun ref_ -> Layout.Frame.Document_pin ref_) reference;
        map (fun command -> Layout.Frame.Command_pin command) text;
        map (fun goal -> Layout.Frame.Agent_pin goal) text;
        map (fun thread -> Layout.Frame.Thread_pin thread) text;
        map (fun integration -> Layout.Frame.Integration_pin integration) text;
      ])

let pinned = Gen.(map2 (fun pin size -> { Layout.Frame.pin; size }) pin (oneof_list [ Layout.Frame.Small; Medium; Wide; Large ]))
let group = Gen.(map2 (fun name tiles -> { Layout.Frame.name; tiles }) text (list_size (int_range 0 4) pinned))
let start = Gen.map (fun groups -> Layout.Frame.Start groups) (Gen.list_size (Gen.int_range 0 4) group)

let home =
  Gen.(
    map2
      (fun dock pages -> Layout.Frame.Home { dock; pages = List.filter_map Layout.Frame.Page.of_pinned pages })
      (list_size (int_range 0 6) pin)
      (list_size (int_range 0 3) (list_size (int_range 0 8) pinned)))

let center =
  Gen.(
    oneof
      [
        map (fun refs -> Layout.Frame.Documents refs) (list_size (int_range 0 3) reference);
        map (fun view -> Layout.Frame.Welcome view) (oneof_list [ "start"; "projects"; "setup"; "a \"quoted\" view" ]);
        map (fun view -> Layout.Frame.Canvas view) (oneof_list [ "agent"; "diff"; "a \"quoted\" view" ]);
        map (fun spaces -> Layout.Frame.Tiles spaces) (list_size (int_range 0 4) space);
        start;
        home;
      ])

let framed center =
  Gen.(
    map3
      (fun (rail, foot) (left, right, bottom) center -> { Layout.Frame.rail; foot; left; right; bottom; center })
      (pair (list_size (int_range 0 5) text) (list_size (int_range 0 2) text))
      (triple dock dock dock)
      center)

let frame = framed center

let print frame = Yojson.Safe.to_string (Layout.Frame.to_wire frame)

let loaded ~name source =
  let pack = "classic-ide" in
  let module_name = Layout.Frame.module_name ~pack ~name in
  let layout = { Value.module_name; name = "layout" } in
  match
    Lang.compile_modules Lang.Calls.pure
      [
        ("Action", Widgets.Library.action);
        ("Bus", Widgets.Library.bus);
        ("Widget", Widgets.Library.widget);
        ("Feed", Widgets.Library.feed);
        ("Auto", Widgets.Library.auto);
        ("Desktop", Widgets.Library.desktop);
        ("Layer", Layers.Library.layer);
        (module_name, source);
      ]
      ~entries:[ { Value.module_name; name = "layer" }; layout ]
  with
  | Error report -> Error report
  | Ok modules -> (
      match Interp.lookup (Interp.load ~budget:(Each 1_000_000) modules) layout with
      | Ok value -> Ok (Wire.json value)
      | Error _ -> Error "the layout did not evaluate")

let cells = function Layout.Frame.Small -> 1 | Medium -> 2 | Wide -> 2 | Large -> 4

let footprint = function Layout.Frame.Small -> (1, 1) | Medium -> (1, 2) | Wide -> (2, 1) | Large -> (2, 2)

let fits_somewhere widgets =
  let rec place taken = function
    | [] -> true
    | (widget : Layout.Frame.pinned) :: rest ->
        let wide, high = footprint widget.size in
        List.exists
          (fun (x, y) ->
            let covered = List.concat_map (fun down -> List.init wide (fun across -> (x + across, y + down))) (List.init high Fun.id) in
            List.for_all (fun (cx, cy) -> cx < 4 && cy < 3 && not (List.mem (cx, cy) taken)) covered && place (covered @ taken) rest)
          (List.concat_map (fun y -> List.init 4 (fun x -> (x, y))) [ 0; 1; 2 ])
  in
  place [] widgets

let size_name = function Layout.Frame.Small -> "Small" | Medium -> "Medium" | Wide -> "Wide" | Large -> "Large"

let paging =
  let harness =
    {elm|module Paging exposing (pageOf, pagedOf)

import Desktop exposing (Page, Pin(..), page, paged)
import Widget


sized : String -> Widget.TileSize
sized name =
    case name of
        "Small" ->
            Widget.Small

        "Medium" ->
            Widget.Medium

        "Wide" ->
            Widget.Wide

        _ ->
            Widget.Large


pinned : List ( String, String ) -> List { pin : Pin, size : Widget.TileSize }
pinned widgets =
    List.map (\( view, size ) -> { pin = ViewPin view, size = sized size }) widgets


pageOf : List ( String, String ) -> Maybe Page
pageOf widgets =
    page (pinned widgets)


pagedOf : List ( String, String ) -> List Page
pagedOf widgets =
    paged (pinned widgets)
|elm}
  in
  let entry name = { Value.module_name = "Paging"; name } in
  match
    Lang.compile_modules Lang.Calls.pure
      [
        ("Action", Widgets.Library.action);
        ("Bus", Widgets.Library.bus);
        ("Widget", Widgets.Library.widget);
        ("Feed", Widgets.Library.feed);
        ("Auto", Widgets.Library.auto);
        ("Desktop", Widgets.Library.desktop);
        ("Paging", harness);
      ]
      ~entries:[ entry "pageOf"; entry "pagedOf" ]
  with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 20_000_000) modules in
      fun name (widgets : Layout.Frame.pinned list) ->
        let argument = Value.V_list (List.mapi (fun index (widget : Layout.Frame.pinned) -> Value.V_tuple [ V_string (string_of_int index); V_string (size_name widget.size) ]) widgets) in
        match Interp.lookup program (entry name) with
        | Ok (V_closure closure) -> ( match Interp.apply program closure argument with Ok value -> Wire.json value | Error _ -> failwith (name ^ " stopped"))
        | _ -> failwith (name ^ " is not a function")

let page_json widgets = `List [ `String "Page"; `List (List.mapi (fun index (widget : Layout.Frame.pinned) -> `Assoc [ ("pin", `List [ `String "ViewPin"; `String (string_of_int index) ]); ("size", `String (size_name widget.size)) ]) widgets) ]
let widgets = Gen.(list_size (int_range 0 14) pinned)
let print_widgets widgets = String.concat " " (List.map (fun (widget : Layout.Frame.pinned) -> size_name widget.size) widgets)

let () =
  Pbt.run
    [
      Test.make ~name:"a home page holds at most its twelve cells, each widget once in order, all placed on its grid; it refuses only two or more" ~count:(Pbt.count 1000) ~print:print_widgets widgets (fun widgets ->
          match Layout.Frame.Page.of_pinned widgets with
          | Some page -> Layout.Frame.Page.pinned page = widgets && List.fold_left (fun sum (widget : Layout.Frame.pinned) -> sum + cells widget.size) 0 widgets <= 12 && fits_somewhere widgets
          | None -> List.fold_left (fun sum (widget : Layout.Frame.pinned) -> sum + cells widget.size) 0 widgets > 12 || List.length widgets > 1);
      Test.make ~name:"a page's every prefix is a page too, and one widget alone always is" ~count:(Pbt.count 500) ~print:print_widgets widgets (fun widgets ->
          Option.is_none (Layout.Frame.Page.of_pinned widgets)
          || List.for_all (fun count -> Option.is_some (Layout.Frame.Page.of_pinned (List.filteri (fun index _ -> index < count) widgets))) (List.init (List.length widgets) Fun.id)
          && List.for_all (fun widget -> Option.is_some (Layout.Frame.Page.of_pinned [ widget ])) widgets);
      Test.make ~name:"Desktop.page in Elm (interpreted) refuses and keeps exactly what the core's page does" ~count:(Pbt.count 300) ~print:print_widgets widgets (fun widgets ->
          paging "pageOf" widgets = Option.fold ~none:(`String "Nothing") ~some:(fun page -> `List [ `String "Just"; page_json (Layout.Frame.Page.pinned page) ]) (Layout.Frame.Page.of_pinned widgets));
      Test.make ~name:"Desktop.paged flows widgets in order onto full pages: each a page, none empty, the next one's first widget never fits the one before"
        ~count:(Pbt.count 300) ~print:print_widgets widgets (fun widgets ->
          match paging "pagedOf" widgets with
          | `List pages ->
              let lists =
                List.map
                  (function
                    | `List [ `String "Page"; `List items ] ->
                        List.map (fun item -> List.nth widgets (int_of_string (Yojson.Safe.Util.(to_string (List.nth (to_list (member "pin" item)) 1))))) items
                    | _ -> [ { Layout.Frame.pin = View_pin "?"; size = Large }; { pin = View_pin "?"; size = Large }; { pin = View_pin "?"; size = Large }; { pin = View_pin "?"; size = Large } ])
                  pages
              in
              List.concat lists = widgets
              && List.for_all (fun page -> page <> [] && Option.is_some (Layout.Frame.Page.of_pinned page)) lists
              && fst
                   (List.fold_left
                      (fun (fine, before) page ->
                        (fine && Option.fold ~none:true ~some:(fun before -> Option.is_none (Layout.Frame.Page.of_pinned (before @ [ List.hd page ]))) before, Some page))
                      (true, None) lists)
          | _ -> false);
      Test.make ~name:"a home page over its cells on the wire is misshaped" ~count:(Pbt.count 300) ~print:print_widgets widgets (fun widgets ->
          let frame = { Layout.Frame.rail = []; foot = []; left = { grid = None; size = 1; shown = Hidden }; right = { grid = None; size = 1; shown = Hidden }; bottom = { grid = None; size = 1; shown = Hidden }; center = Documents [] } in
          let wire =
            match Layout.Frame.to_wire frame with
            | `Assoc members -> `Assoc (List.map (fun (key, value) -> if key = "center" then (key, `List [ `String "Home"; `Assoc [ ("dock", `List []); ("pages", `List [ page_json widgets ]) ] ]) else (key, value)) members)
            | other -> other
          in
          match (Layout.Frame.of_wire wire, Layout.Frame.Page.of_pinned widgets) with
          | Error (`Frame (Layout.Frame.Misshaped _)), None -> true
          | Ok { center = Home { pages = [ page ]; _ }; _ }, Some kept -> List.map (fun (widget : Layout.Frame.pinned) -> widget.size) (Layout.Frame.Page.pinned page) = List.map (fun (widget : Layout.Frame.pinned) -> widget.size) (Layout.Frame.Page.pinned kept)
          | _ -> false);
      Test.make ~name:"a frame with a home screen reads back from its wire JSON as itself, and Save layout as code keeps it" ~count:(Pbt.count 12) ~print:Print.(pair Fun.id print) Gen.(pair text (framed home)) (fun (name, frame) ->
          Layout.Frame.of_wire (Layout.Frame.to_wire frame) = Ok frame
          &&
          match loaded ~name (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame)) with
          | Error report -> Test.fail_reportf "did not load: %s\n%s" report (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame))
          | Ok json -> Layout.Frame.of_wire (Yojson.Safe.Util.member "frame" json) = Ok frame);
      Test.make ~name:"a frame reads back from its wire JSON as itself" ~count:(Pbt.count 1000) ~print frame (fun frame ->
          Layout.Frame.of_wire (Layout.Frame.to_wire frame) = Ok frame);
      Test.make ~name:"Save layout as code: the layer written for a frame compiles, and the layout it defines is that frame under that name"
        ~count:(Pbt.count 12) ~print:Print.(pair Fun.id print) Gen.(pair text frame) (fun (name, frame) ->
          match loaded ~name (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame)) with
          | Error report -> Test.fail_reportf "did not load: %s\n%s" report (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame))
          | Ok json ->
              Yojson.Safe.Util.member "name" json = `String name
              && Layout.Frame.of_wire (Yojson.Safe.Util.member "frame" json) = Ok frame);
      Test.make ~name:"a frame with a start screen reads back from its wire JSON as itself" ~count:(Pbt.count 1000) ~print (framed start) (fun frame ->
          Layout.Frame.of_wire (Layout.Frame.to_wire frame) = Ok frame);
      Test.make ~name:"a start screen that does not fit (an unknown pin, a size that is not one, a group with no name) is misshaped"
        ~count:(Pbt.count 300)
        ~print:Print.(pair print (function `Pin -> "pin" | `Size -> "size" | `Name -> "name"))
        Gen.(pair (framed start) (oneof_list [ `Pin; `Size; `Name ]))
        (fun (frame, broken) ->
          let wire = Layout.Frame.to_wire frame in
          let spoiled =
            match wire with
            | `Assoc members ->
                `Assoc
                  (List.map
                     (fun (key, value) ->
                       if key <> "center" then (key, value)
                       else
                         ( key,
                           `List
                             [
                               `String "Start";
                               `List
                                 [
                                   `Assoc
                                     (match broken with
                                     | `Name -> [ ("tiles", `List []) ]
                                     | (`Pin | `Size) as part ->
                                         [
                                           ("name", `String "Broken");
                                           ( "tiles",
                                             `List
                                               [
                                                 `Assoc
                                                   [
                                                     ("pin", match part with `Pin -> `List [ `String "WidgetPin"; `String "x" ] | `Size -> `List [ `String "ViewPin"; `String "x" ]);
                                                     ("size", match part with `Size -> `String "Huge" | `Pin -> `String "Small");
                                                   ];
                                               ] );
                                         ]);
                                 ];
                             ] ))
                     members)
            | other -> other
          in
          match Layout.Frame.of_wire spoiled with Error (`Frame (Layout.Frame.Misshaped _)) -> true | Ok _ -> false);
      Test.make ~name:"Save layout as code over a start screen: the layer compiles, and the layout it defines is that frame under that name"
        ~count:(Pbt.count 12) ~print:Print.(pair Fun.id print) Gen.(pair text (framed start)) (fun (name, frame) ->
          match loaded ~name (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame)) with
          | Error report -> Test.fail_reportf "did not load: %s\n%s" report (Result.get_ok (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame))
          | Ok json ->
              Yojson.Safe.Util.member "name" json = `String name
              && Layout.Frame.of_wire (Yojson.Safe.Util.member "frame" json) = Ok frame);
      Test.make ~name:"a saved layout is only ever written inside the person's layers; a name that is not a pack's is refused"
        ~count:(Pbt.count 200)
        ~print:Print.(pair Fun.id Fun.id)
        Gen.(pair (oneof [ oneof_list [ "classic-ide"; "../escape"; "a/b"; ""; ".."; "Pack"; "my-pack2" ]; Pbt.utf8 ]) text)
        (fun (pack, name) ->
          let folder = Filename.temp_dir "teaide-layer-" "" in
          let frame = { Layout.Frame.rail = []; foot = []; left = { grid = None; size = 1; shown = Hidden }; right = { grid = None; size = 1; shown = Hidden }; bottom = { grid = None; size = 1; shown = Hidden }; center = Documents [] } in
          let written = Layout.Layer.save ~folder ~pack ~name (Layout.Frame.to_wire frame) in
          ignore (Sys.command ("rm -rf " ^ Filename.quote folder));
          match written with
          | Ok path -> Filename.dirname path = folder && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) pack && pack <> ""
          | Error (`Layer (Layout.Layer.Unnamed _)) ->
              pack = ""
              || (not (String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) pack))
              || Result.is_error (Elm_source.Module_name.of_string (Layout.Frame.module_name ~pack ~name))
          | Error (`Layer (Layout.Layer.Unreadable _ | Layout.Layer.Unwritable _)) -> false);
      Test.make ~name:"a saved layout's module name is an Elm module name made from the pack and the layout" ~count:(Pbt.count 1000) text (fun name ->
          let made = Layout.Frame.module_name ~pack:"classic-ide" ~name in
          String.starts_with ~prefix:"ClassicIdeLayout" made
          && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false) made);
    ]
