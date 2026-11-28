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
        oneof_list [ Layout.Frame.Agents_board; Gallery; Projects; Newest_review ];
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

let group =
  Gen.(
    map2
      (fun name tiles -> { Layout.Frame.name; tiles })
      text
      (list_size (int_range 0 4)
         (map2
            (fun pin size -> { Layout.Frame.pin; size })
            (oneof
               [
                 map (fun view -> Layout.Frame.View_pin view) text;
                 map (fun ref_ -> Layout.Frame.Document_pin ref_) reference;
                 map (fun command -> Layout.Frame.Command_pin command) text;
                 map (fun goal -> Layout.Frame.Agent_pin goal) text;
                 map (fun thread -> Layout.Frame.Thread_pin thread) text;
                 map (fun integration -> Layout.Frame.Integration_pin integration) text;
               ])
            (oneof_list [ Layout.Frame.Small; Medium; Wide; Large ]))))

let start = Gen.map (fun groups -> Layout.Frame.Start groups) (Gen.list_size (Gen.int_range 0 4) group)

let center =
  Gen.(
    oneof
      [
        map (fun refs -> Layout.Frame.Documents refs) (list_size (int_range 0 3) reference);
        map (fun view -> Layout.Frame.Welcome view) (oneof_list [ "start"; "projects"; "setup"; "a \"quoted\" view" ]);
        map (fun view -> Layout.Frame.Canvas view) (oneof_list [ "agent"; "diff"; "a \"quoted\" view" ]);
        map (fun spaces -> Layout.Frame.Tiles spaces) (list_size (int_range 0 4) space);
        start;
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

let () =
  Pbt.run
    [
      Test.make ~name:"a frame reads back from its wire JSON as itself" ~count:(Pbt.count 1000) ~print frame (fun frame ->
          Layout.Frame.of_wire (Layout.Frame.to_wire frame) = Ok frame);
      Test.make ~name:"Save layout as code: the layer written for a frame compiles, and the layout it defines is that frame under that name"
        ~count:(Pbt.count 12) ~print:Print.(pair Fun.id print) Gen.(pair text frame) (fun (name, frame) ->
          match loaded ~name (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame) with
          | Error report -> Test.fail_reportf "did not load: %s\n%s" report (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame)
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
          match loaded ~name (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame) with
          | Error report -> Test.fail_reportf "did not load: %s\n%s" report (Layout.Frame.to_elm ~pack:"classic-ide" ~name frame)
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
          | Error (`Layer (Layout.Layer.Unnamed _)) -> pack = "" || not (String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) pack)
          | Error (`Layer (Layout.Layer.Unreadable _ | Layout.Layer.Unwritable _)) -> false);
      Test.make ~name:"a saved layout's module name is an Elm module name made from the pack and the layout" ~count:(Pbt.count 1000) text (fun name ->
          let made = Layout.Frame.module_name ~pack:"classic-ide" ~name in
          String.starts_with ~prefix:"ClassicIdeLayout" made
          && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false) made);
    ]
