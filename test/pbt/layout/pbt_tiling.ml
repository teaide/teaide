(* The shell's tiling module (shell/src/Tiling.elm), interpreted by teagent: the same Elm the compositor compiles
   decides where the tiles of a tiled preset stand after any sequence of the person's operations. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (geometry, nudges, run)";
      "";
      "import Tiling exposing (..)";
      "";
      "";
      "area : Rect";
      "area =";
      "    { x = 0, y = 0, width = 1600, height = 1000 }";
      "";
      "";
      "kept : Int -> String -> Int -> Maybe Int";
      "kept seed split index =";
      "    if seed == 0 then";
      "        Nothing";
      "";
      "    else";
      "        Just (modBy 400 (seed * (index + 3) + String.length split * 13) + 1)";
      "";
      "";
      "laid : Int -> Tiling -> List ( String, Rect )";
      "laid seed tiling =";
      "    Maybe.withDefault [] (Maybe.map (rects area (kept seed)) (tree tiling))";
      "";
      "";
      "direction : Int -> Toward";
      "direction at =";
      "    case modBy 4 at of";
      "        0 ->";
      "            Leftward";
      "";
      "        1 ->";
      "            Rightward";
      "";
      "        2 ->";
      "            Upward";
      "";
      "        _ ->";
      "            Downward";
      "";
      "";
      "applied : ( Int, Int, String ) -> Tiling -> Tiling";
      "applied ( code, at, key ) tiling =";
      "    let";
      "        moved act =";
      "            Maybe.withDefault tiling (Maybe.andThen (\\from -> Maybe.map act (toward (direction at) (laid 0 tiling) from)) (focused tiling))";
      "    in";
      "    case code of";
      "        0 ->";
      "            insert key tiling";
      "";
      "        1 ->";
      "            close key tiling";
      "";
      "        2 ->";
      "            focus key tiling";
      "";
      "        3 ->";
      "            moved (\\to -> focus to tiling)";
      "";
      "        4 ->";
      "            moved (\\to -> swap to tiling)";
      "";
      "        5 ->";
      "            send at tiling";
      "";
      "        6 ->";
      "            show at tiling";
      "";
      "        7 ->";
      "            promote tiling";
      "";
      "        8 ->";
      "            step (if at > 4 then 1 else -1) tiling";
      "";
      "        9 ->";
      "            nextLayout tiling";
      "";
      "        10 ->";
      "            monocle tiling";
      "";
      "        11 ->";
      "            turn tiling";
      "";
      "        12 ->";
      "            Maybe.withDefault tiling (Maybe.map (\\old -> replace old key tiling) (focused tiling))";
      "";
      "        13 ->";
      "            place at key tiling";
      "";
      "        14 ->";
      "            restored (saved tiling)";
      "";
      "        16 ->";
      "            Maybe.withDefault tiling (Maybe.map (\\from -> moveBeside from key (if at > 4 then After else Before) tiling) (focused tiling))";
      "";
      "        _ ->";
      "            lay";
      "                (case modBy 3 at of";
      "                    0 ->";
      "                        Dwindle";
      "";
      "                    1 ->";
      "                        Master";
      "";
      "                    _ ->";
      "                        Even";
      "                )";
      "                tiling";
      "";
      "";
      "built : List ( Int, Int, String ) -> Tiling";
      "built ops =";
      "    List.foldl applied (start []) ops";
      "";
      "";
      "run : List ( Int, Int, String ) -> Saved";
      "run ops =";
      "    saved (built ops)";
      "";
      "";
      "geometry : List ( Int, Int, String ) -> Int -> List ( String, Rect, List (Maybe String) )";
      "geometry ops seed =";
      "    let";
      "        tiling =";
      "            built ops";
      "";
      "        placed =";
      "            laid seed tiling";
      "    in";
      "    List.map (\\( key, rect ) -> ( key, rect, List.map (\\at -> toward (direction at) placed key) [ 0, 1, 2, 3 ] )) placed";
      "";
      "";
      "nudges : List ( Int, Int, String ) -> List ( String, List (Maybe { split : String, handle : Int, by : Int }), List ( String, Int ) )";
      "nudges ops =";
      "    let";
      "        tiling =";
      "            built ops";
      "";
      "        splits found =";
      "            case found of";
      "                Leaf _ ->";
      "                    []";
      "";
      "                Split split ->";
      "                    ( split.key, List.length split.parts ) :: List.concatMap (\\( _, part ) -> splits part) split.parts";
      "    in";
      "    case tree tiling of";
      "        Nothing ->";
      "            []";
      "";
      "        Just laidOut ->";
      "            List.map (\\key -> ( key, List.map (\\at -> nudge (direction at) 16 laidOut key) [ 0, 1, 2, 3 ], splits laidOut )) (current tiling).tiles";
      "";
    ]

let program, entries =
  let entry name = { Value.module_name = "Harness"; name } in
  let names = [ "run"; "geometry"; "nudges" ] in
  match Lang.compile_modules Lang.Calls.pure [ ("Tiling", source); ("Harness", harness) ] ~entries:(List.map entry names) with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 20_000_000) modules in
      ( program,
        List.map
          (fun name -> match Interp.lookup program (entry name) with Ok (V_closure closure) -> (name, closure) | _ -> failwith ("Harness." ^ name ^ " is not a function"))
          names )

let ops_value ops = Value.V_list (List.map (fun (code, at, key) -> Value.V_tuple [ V_number (float_of_int code); V_number (float_of_int at); V_string key ]) ops)

let called name arguments =
  let rec go value = function
    | [] -> Ok value
    | argument :: rest -> (
        match value with Value.V_closure closure -> Result.bind (Interp.apply program closure argument) (fun next -> go next rest) | _ -> Error (`Interp (Interp.Stuck "not a function")))
  in
  match go (Value.V_closure (List.assoc name entries)) arguments with Ok value -> Wire.json value | Error _ -> failwith ("Harness." ^ name ^ " stopped")

let keys = List.init 7 (fun index -> Printf.sprintf "tab:file%d.ts" index) @ [ "view:explorer"; "view:terminal"; "view:terminal~2"; "view:agent" ]

let op =
  Gen.(
    oneof_weighted
      [
        (6, map (fun key -> (0, 0, key)) (oneof_list keys));
        (2, map (fun key -> (1, 0, key)) (oneof_list keys));
        (2, map (fun key -> (2, 0, key)) (oneof_list keys));
        (3, map (fun at -> (3, at, "")) (int_range 0 3));
        (2, map (fun at -> (4, at, "")) (int_range 0 3));
        (2, map (fun at -> (5, at, "")) (int_range 0 10));
        (2, map (fun at -> (6, at, "")) (int_range 0 10));
        (1, return (7, 0, ""));
        (1, map (fun at -> (8, at, "")) (int_range 0 9));
        (1, return (9, 0, ""));
        (1, return (10, 0, ""));
        (1, return (11, 0, ""));
        (1, map (fun key -> (12, 0, key)) (oneof_list keys));
        (1, map2 (fun at key -> (13, at, key)) (int_range 1 9) (oneof_list keys));
        (1, return (14, 0, ""));
        (1, map (fun at -> (15, at, "")) (int_range 0 2));
        (2, map2 (fun at key -> (16, at, key)) (int_range 0 9) (oneof_list keys));
      ])

let ops = Gen.(list_size (int_range 0 40) op)
let print_ops ops = String.concat "; " (List.map (fun (code, at, key) -> Printf.sprintf "%d/%d/%s" code at key) ops)

(** A workspace as the module saved it. *)
type space = { number : int; layout : Yojson.Safe.t; tiles : string list; focus : int }

let strings = function `List items -> List.map (function `String text -> text | _ -> "?") items | _ -> []
let int = function `Int value -> value | `Float value -> int_of_float value | _ -> -1

let read json =
  let member = Yojson.Safe.Util.member in
  let spaces =
    match member "spaces" json with
    | `List items -> List.map (fun item -> { number = int (member "space" item); layout = member "layout" item; tiles = strings (member "tiles" item); focus = int (member "focus" item) }) items
    | _ -> []
  in
  (spaces, int (member "current" json))

let run ops = read (called "run" [ ops_value ops ])
let tiles (spaces, _) = List.concat_map (fun space -> space.tiles) spaces
let focused (spaces, current) = Option.bind (List.find_opt (fun space -> space.number = current) spaces) (fun space -> List.nth_opt space.tiles space.focus)
let space_of (spaces, _) at = List.find (fun space -> space.number = at) spaces

let checked name ?(count = 300) check = Test.make ~name ~count:(Pbt.count count) ~print:print_ops ops check

let () =
  Pbt.run
    [
      checked "every tile is on one workspace, once, after any sequence of operations; nine workspaces, the current one among them" (fun ops ->
          let ((spaces, current) as state) = run ops in
          let all = tiles state in
          List.length spaces = 9
          && List.map (fun space -> space.number) spaces = List.init 9 (fun index -> index + 1)
          && current >= 1 && current <= 9
          && List.length all = List.length (List.sort_uniq compare all));
      checked "the tiles are what was opened, less what was closed, a replaced tile giving way to its replacement" (fun ops ->
          let rec go state = function
            | [] -> true
            | (code, at, key) :: rest ->
                let before = List.sort compare (tiles state) in
                let next = run_upto ops (List.length ops - List.length rest) in
                let now = List.sort compare (tiles next) in
                let ok =
                  match code with
                  | 0 -> now = List.sort_uniq compare (key :: before)
                  | 13 -> if at >= 1 && at <= 9 then now = List.sort_uniq compare (key :: before) else now = before
                  | 1 -> now = List.filter (( <> ) key) before
                  | 12 -> (
                      match focused state with
                      | None -> now = before
                      | Some _ when List.mem key before -> now = before
                      | Some old -> now = List.sort compare (key :: List.filter (( <> ) old) before))
                  | _ -> now = before
                in
                ok && go next rest
          and run_upto ops n = run (List.filteri (fun index _ -> index < n) ops) in
          go (run []) ops);
      checked "the focus is always a tile of its workspace, and a workspace with tiles has one focused" (fun ops ->
          let spaces, _ = run ops in
          List.for_all (fun space -> if space.tiles = [] then space.focus = 0 else space.focus >= 0 && space.focus < List.length space.tiles) spaces);
      checked "the layout's rectangles tile the area: inside it, apart, adding up to it, each tile of the workspace once (monocle: the focused one)" (fun ops ->
          List.for_all
            (fun seed ->
              let placed =
                match called "geometry" [ ops_value ops; V_number (float_of_int seed) ] with
                | `List items ->
                    List.map
                      (function
                        | `List [ `String key; rect; _ ] ->
                            let field name = int (Yojson.Safe.Util.member name rect) in
                            (key, (field "x", field "y", field "width", field "height"))
                        | _ -> ("?", (0, 0, 0, 0)))
                      items
                | _ -> []
              in
              let spaces, current = run ops in
              let space = List.find (fun space -> space.number = current) spaces in
              let monocle = match space.layout with `List (`String "Monocle" :: _) -> true | _ -> false in
              let expected = if monocle then Option.to_list (List.nth_opt space.tiles space.focus) else space.tiles in
              let inside (x, y, w, h) = x >= 0 && y >= 0 && w >= 0 && h >= 0 && x + w <= 1600 && y + h <= 1000 in
              let apart (x1, y1, w1, h1) (x2, y2, w2, h2) = x1 + w1 <= x2 || x2 + w2 <= x1 || y1 + h1 <= y2 || y2 + h2 <= y1 in
              let rec pairwise = function [] -> true | (_, r) :: rest -> List.for_all (fun (_, other) -> apart r other) rest && pairwise rest in
              List.sort compare (List.map fst placed) = List.sort compare expected
              && List.for_all (fun (_, rect) -> inside rect) placed
              && pairwise placed
              && (placed = [] || List.fold_left (fun sum (_, (_, _, w, h)) -> sum + (w * h)) 0 placed = 1600 * 1000))
            [ 0; 7; 123 ]);
      checked "directional focus is consistent: going one way and back returns whenever the tile it reached has one neighbour back there" (fun ops ->
          match called "geometry" [ ops_value ops; V_number 0. ] with
          | `List items ->
              let placed =
                List.map
                  (function
                    | `List [ `String key; rect; `List neighbours ] ->
                        let field name = int (Yojson.Safe.Util.member name rect) in
                        (key, (field "x", field "y", field "width", field "height"), List.map (function `List [ `String "Just"; `String to_ ] -> Some to_ | _ -> None) neighbours)
                    | _ -> ("?", (0, 0, 0, 0), []))
                  items
              in
              let opposite = function 0 -> 1 | 1 -> 0 | 2 -> 3 | _ -> 2 in
              let touching (x, y, w, h) way (x2, y2, w2, h2) =
                match way with
                | 0 -> x2 + w2 = x && min (y + h) (y2 + h2) - max y y2 > 0
                | 1 -> x2 = x + w && min (y + h) (y2 + h2) - max y y2 > 0
                | 2 -> y2 + h2 = y && min (x + w) (x2 + w2) - max x x2 > 0
                | _ -> y2 = y + h && min (x + w) (x2 + w2) - max x x2 > 0
              in
              List.for_all
                (fun (key, _, neighbours) ->
                  List.for_all
                    (fun way ->
                      match List.nth neighbours way with
                      | None -> true
                      | Some reached -> (
                          match List.find_opt (fun (other, _, _) -> other = reached) placed with
                          | None -> false
                          | Some (_, rect, back) ->
                              let behind = List.filter (fun (other, r, _) -> other <> reached && touching rect (opposite way) r) placed in
                              match behind with [ (only, _, _) ] when only = key -> List.nth back (opposite way) = Some key | _ -> true))
                    [ 0; 1; 2; 3 ])
                placed
          | _ -> false);
      checked "a keyboard resize names a split of the layout and one of its sashes" (fun ops ->
          match called "nudges" [ ops_value ops ] with
          | `List items ->
              List.for_all
                (function
                  | `List [ `String _; `List nudges; `List splits ] ->
                      let splits = List.map (function `List [ `String key; count ] -> (key, int count) | _ -> ("?", 0)) splits in
                      List.for_all
                        (function
                          | `List [ `String "Just"; found ] -> (
                              let split = match Yojson.Safe.Util.member "split" found with `String key -> key | _ -> "?" in
                              let handle = int (Yojson.Safe.Util.member "handle" found) in
                              match List.assoc_opt split splits with Some count -> handle >= 0 && handle < count - 1 | None -> false)
                          | _ -> true)
                        nudges
                  | _ -> false)
                items
          | _ -> false);
      checked "switching layouts keeps every workspace's tiles, their order and the focus" (fun ops ->
          let before = run ops in
          List.for_all
            (fun extra ->
              let after = run (ops @ extra) in
              List.for_all2 (fun a b -> a.tiles = b.tiles && a.focus = b.focus) (fst before) (fst after))
            [ [ (9, 0, "") ]; [ (10, 0, "") ]; [ (11, 0, "") ]; [ (15, 0, "") ]; [ (15, 1, "") ]; [ (15, 2, "") ]; [ (9, 0, ""); (9, 0, ""); (10, 0, "") ] ]);
      checked "sending the focused tile to another workspace and back puts it back: that workspace is as it was, the tile is focused again where it came from, in its place unless it was the last" (fun ops ->
          let ((spaces, current) as before) = run ops in
          match focused before with
          | None -> true
          | Some key ->
              List.for_all
                (fun target ->
                  if target = current then true
                  else
                    let after = run (ops @ [ (5, target, ""); (6, target, ""); (5, current, ""); (6, current, "") ]) in
                    let was = space_of before current and now = space_of after current in
                    let there = space_of before target and there_now = space_of after target in
                    let last = List.nth was.tiles (List.length was.tiles - 1) = key in
                    there.tiles = there_now.tiles
                    && focused after = Some key
                    && List.sort compare was.tiles = List.sort compare now.tiles
                    && (last || was.tiles = now.tiles)
                    && List.length spaces = 9)
                [ 1; 5; 9 ]);
      checked "the tiling reads back from what the layout store keeps as itself" (fun ops -> run ops = run (ops @ [ (14, 0, "") ]));
    ]
