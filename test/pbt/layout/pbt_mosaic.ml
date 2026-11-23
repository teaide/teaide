(* The shell's start screen module (shell/src/Mosaic.elm), interpreted by teagent: the same Elm the compositor compiles
   keeps the live tiles' groups and packs each group on its grid after any sequence of the person's operations. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (packed, packedIn, remade, spotted, trace)";
      "";
      "import Mosaic exposing (..)";
      "";
      "";
      "sizeFrom : Int -> Size";
      "sizeFrom code =";
      "    case modBy 4 code of";
      "        0 ->";
      "            Small";
      "";
      "        1 ->";
      "            Medium";
      "";
      "        2 ->";
      "            Wide";
      "";
      "        _ ->";
      "            Large";
      "";
      "";
      "tileFrom : ( String, Int ) -> Tile";
      "tileFrom ( key, code ) =";
      "    { key = key, size = sizeFrom code }";
      "";
      "";
      "nth : Int -> List Int -> Int";
      "nth index ints =";
      "    Maybe.withDefault 0 (List.head (List.drop index ints))";
      "";
      "";
      "applied : ( Int, List Int, String ) -> Mosaic -> Mosaic";
      "applied ( code, ints, key ) mosaic =";
      "    case code of";
      "        0 ->";
      "            pin key (sizeFrom (nth 0 ints)) mosaic";
      "";
      "        1 ->";
      "            pinTo (nth 0 ints) key (sizeFrom (nth 1 ints)) mosaic";
      "";
      "        2 ->";
      "            unpin key mosaic";
      "";
      "        3 ->";
      "            resize key (sizeFrom (nth 0 ints)) mosaic";
      "";
      "        4 ->";
      "            move key (Into (nth 0 ints) (nth 1 ints)) mosaic";
      "";
      "        5 ->";
      "            move key (Apart (nth 0 ints)) mosaic";
      "";
      "        6 ->";
      "            rename (nth 0 ints) key mosaic";
      "";
      "        _ ->";
      "            ungroup (nth 0 ints) mosaic";
      "";
      "";
      "started : List ( String, List ( String, Int ) ) -> Mosaic";
      "started declared =";
      "    make (List.map (\\( name, tiles ) -> { name = name, tiles = List.map tileFrom tiles }) declared)";
      "";
      "";
      "built : List ( String, List ( String, Int ) ) -> List ( Int, List Int, String ) -> Mosaic";
      "built declared ops =";
      "    List.foldl applied (started declared) ops";
      "";
      "";
      "trace : List ( String, List ( String, Int ) ) -> List ( Int, List Int, String ) -> List (List Group)";
      "trace declared ops =";
      "    let";
      "        step op ( mosaic, seen ) =";
      "            let";
      "                next =";
      "                    applied op mosaic";
      "            in";
      "            ( next, groups next :: seen )";
      "";
      "        first =";
      "            started declared";
      "    in";
      "    List.reverse (Tuple.second (List.foldl step ( first, [ groups first ] ) ops))";
      "";
      "";
      "packed : Int -> List ( String, Int ) -> List Placed";
      "packed width tiles =";
      "    pack (Across width) (List.map tileFrom tiles)";
      "";
      "";
      "packedIn : List ( String, List ( String, Int ) ) -> List ( Int, List Int, String ) -> Int -> List (List Placed)";
      "packedIn declared ops width =";
      "    List.map (\\group -> pack (Across width) group.tiles) (groups (built declared ops))";
      "";
      "";
      "remade : List ( String, List ( String, Int ) ) -> List ( Int, List Int, String ) -> List Group";
      "remade declared ops =";
      "    groups (make (groups (built declared ops)))";
      "";
      "";
      "spotted : List ( String, List ( String, Int ) ) -> List ( Int, List Int, String ) -> Int -> String -> ( Int, Int, Int ) -> ( Maybe Int, List Group )";
      "spotted declared ops index dragged ( width, x, y ) =";
      "    let";
      "        mosaic =";
      "            built declared ops";
      "";
      "        tiles =";
      "            Maybe.withDefault [] (Maybe.map .tiles (List.head (List.drop index (groups mosaic))))";
      "";
      "        found =";
      "            spot (Across width) dragged tiles ( x, y )";
      "    in";
      "    ( found, groups (Maybe.withDefault mosaic (Maybe.map (\\to -> move dragged (Into index to) mosaic) found)) )";
      "";
    ]

let program, entries =
  let entry name = { Value.module_name = "Harness"; name } in
  let names = [ "trace"; "packed"; "packedIn"; "remade"; "spotted" ] in
  match Lang.compile_modules Lang.Calls.pure [ ("Mosaic", source); ("Harness", harness) ] ~entries:(List.map entry names) with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 20_000_000) modules in
      ( program,
        List.map
          (fun name -> match Interp.lookup program (entry name) with Ok (V_closure closure) -> (name, closure) | _ -> failwith ("Harness." ^ name ^ " is not a function"))
          names )

let called name arguments =
  let rec go value = function
    | [] -> Ok value
    | argument :: rest -> (
        match value with Value.V_closure closure -> Result.bind (Interp.apply program closure argument) (fun next -> go next rest) | _ -> Error (`Interp (Interp.Stuck "not a function")))
  in
  match go (Value.V_closure (List.assoc name entries)) arguments with Ok value -> Wire.json value | Error _ -> failwith ("Harness." ^ name ^ " stopped")

(** A tile as the module keeps it: what it shows and its size's constructor name. *)
type tile = { key : string; size : string }

(** A group as the module keeps it. *)
type group = { name : string; tiles : tile list }

(** A tile with its place on its group's grid. *)
type placed = { tile : tile; x : int; y : int; width : int; height : int }

(** A sequence of the person's operations over a start screen made from declared groups. *)
type case = { declared : (string * (string * int) list) list; ops : (int * int list * string) list }

let number value = Value.V_number (float_of_int value)

let case_values case =
  [
    Value.V_list
      (List.map (fun (name, tiles) -> Value.V_tuple [ V_string name; V_list (List.map (fun (key, code) -> Value.V_tuple [ V_string key; number code ]) tiles) ]) case.declared);
    V_list (List.map (fun (code, ints, key) -> Value.V_tuple [ number code; V_list (List.map number ints); V_string key ]) case.ops);
  ]

let tile_of json = { key = Yojson.Safe.Util.(to_string (member "key" json)); size = Yojson.Safe.Util.(to_string (member "size" json)) }
let groups_of json = List.map (fun group -> { name = Yojson.Safe.Util.(to_string (member "name" group)); tiles = List.map tile_of Yojson.Safe.Util.(to_list (member "tiles" group)) }) (Yojson.Safe.Util.to_list json)

let placed_of json =
  let field name = Yojson.Safe.Util.(to_int (member name json)) in
  { tile = tile_of json; x = field "x"; y = field "y"; width = field "width"; height = field "height" }

let trace case = List.map groups_of (Yojson.Safe.Util.to_list (called "trace" (case_values case)))
let final case = List.nth (trace case) (List.length case.ops)
let keys groups = List.concat_map (fun group -> List.map (fun tile -> tile.key) group.tiles) groups
let set groups = List.sort compare (keys groups)
let sizes = [ "Small"; "Medium"; "Wide"; "Large" ]

let packed width tiles =
  let code tile = Option.value ~default:0 (List.find_index (String.equal tile.size) sizes) in
  List.map placed_of (Yojson.Safe.Util.to_list (called "packed" [ number width; V_list (List.map (fun tile -> Value.V_tuple [ V_string tile.key; number (code tile) ]) tiles) ]))
let without key groups = List.filter (fun group -> group.tiles <> []) (List.map (fun group -> { group with tiles = List.filter (fun tile -> tile.key <> key) group.tiles }) groups)
let source_of key groups = List.find_index (fun group -> List.exists (fun tile -> tile.key = key) group.tiles) groups

let packs_well case =
  let groups = final case in
  List.for_all
    (fun asked ->
      let width = max 4 (2 * (asked / 2)) in
      let laid () = List.map (fun items -> List.map placed_of (Yojson.Safe.Util.to_list items)) (Yojson.Safe.Util.to_list (called "packedIn" (case_values case @ [ number asked ]))) in
      let all = laid () in
      let cells = function "Small" -> (1, 1) | "Medium" -> (2, 2) | "Wide" -> (4, 2) | _ -> (4, 4) in
      let apart a b = a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y in
      let rec pairwise = function [] -> true | first :: rest -> List.for_all (apart first) rest && pairwise rest in
      List.length all = List.length groups
      && all = laid ()
      && List.for_all2
           (fun group placed ->
             List.map (fun found -> found.tile) placed = group.tiles
             && List.for_all
                  (fun found ->
                    (found.width, found.height) = cells found.tile.size
                    && found.x >= 0 && found.y >= 0
                    && found.x + found.width <= width
                    && (found.width = 1 || (found.x mod 2 = 0 && found.y mod 2 = 0)))
                  placed
             && pairwise placed
             && packed asked group.tiles = placed)
           groups all)
    [ 3; 4; 5; 6; 8 ]

let key = Gen.oneof_list [ "view:agent"; "view:explorer"; "tab:src/a.ts"; "tab:src/b.ts"; "command:x"; "agent:g1"; "agent:g2"; "thread:t1"; "integration:github" ]
let names = Gen.oneof_list [ " Agents "; "Code"; ""; "  "; "Project x"; "\tDocs\n" ]

let case =
  Gen.(
    let size = int_range 0 3 in
    let op =
      oneof_weighted
        [
          (4, map2 (fun key size -> (0, [ size ], key)) key size);
          (3, map3 (fun at key size -> (1, [ at; size ], key)) (int_range (-2) 5) key size);
          (2, map (fun key -> (2, [], key)) key);
          (2, map2 (fun key size -> (3, [ size ], key)) key size);
          (3, map3 (fun key into at -> (4, [ into; at ], key)) key (int_range (-1) 5) (int_range (-1) 8));
          (2, map2 (fun key at -> (5, [ at ], key)) key (int_range (-1) 5));
          (1, map2 (fun at name -> (6, [ at ], name)) (int_range (-1) 4) names);
          (1, map (fun at -> (7, [ at ], "")) (int_range (-1) 4));
        ]
    in
    map2
      (fun declared ops -> { declared; ops })
      (list_size (int_range 0 3) (pair names (list_size (int_range 0 4) (pair key size))))
      (list_size (int_range 0 30) op))

let print_case case =
  Printf.sprintf "declared %s; ops %s"
    (String.concat " | " (List.map (fun (name, tiles) -> Printf.sprintf "%S: %s" name (String.concat "," (List.map (fun (key, code) -> Printf.sprintf "%s/%d" key code) tiles))) case.declared))
    (String.concat "; " (List.map (fun (code, ints, key) -> Printf.sprintf "%d[%s]%s" code (String.concat "," (List.map string_of_int ints)) key) case.ops))

let checked name gen print check = Test.make ~name ~count:(Pbt.count 200) ~print gen check
let with_op extra = Gen.map2 (fun case op -> { case with ops = case.ops @ [ op ] }) case extra

let () =
  Pbt.run
    [
      checked "every key is in one group, once, and no group is empty, after any sequence of operations" case print_case (fun case ->
          List.for_all (fun groups -> List.for_all (fun group -> group.tiles <> []) groups && List.length (keys groups) = List.length (set groups)) (trace case));
      checked "the keys are what was pinned less what was unpinned; nothing else changes them" case print_case (fun case ->
          let states = trace case in
          List.for_all2
            (fun (before, after) (code, _, key) ->
              let expected = match code with 0 | 1 -> List.sort_uniq compare (key :: keys before) | 2 -> List.filter (( <> ) key) (set before) | _ -> set before in
              set after = expected && (code > 1 || not (List.mem key (keys before)) || after = before))
            (List.combine (List.filteri (fun index _ -> index < List.length case.ops) states) (List.tl states))
            case.ops);
      checked "every group packs on grids 4, 6 and 8 wide: inside, apart, each tile once at its size, even tiles on even cells, the same every time and alone or in the mosaic" case print_case packs_well;
      checked "a resize changes that tile's size only, and every tile is still placed without overlap"
        (with_op (Gen.map2 (fun key size -> (3, [ size ], key)) key (Gen.oneof_list [ 1; 2; 3 ])))
        print_case
        (fun case ->
          let before = final { case with ops = List.filteri (fun index _ -> index < List.length case.ops - 1) case.ops } and after = final case in
          let key, code = match List.rev case.ops with (_, [ code ], key) :: _ -> (key, code) | _ -> ("", 0) in
          let resized = List.map (fun group -> { group with tiles = List.map (fun tile -> if tile.key = key then { tile with size = List.nth sizes code } else tile) group.tiles }) before in
          after = resized && packs_well case);
      checked "moving into a group puts the tile there at the index, past the end last, a group out of range is a new last one, every other tile keeps its group and order"
        (with_op (Gen.map3 (fun key into at -> (4, [ into; at ], key)) key (Gen.int_range (-1) 5) (Gen.int_range (-1) 8)))
        print_case
        (fun case ->
          let states = trace case in
          let before = List.nth states (List.length states - 2) and after = final case in
          let key, into, at = match List.rev case.ops with (_, [ into; at ], key) :: _ -> (key, into, at) | _ -> ("", 0, 0) in
          Option.fold ~none:(after = before)
            ~some:(fun source ->
              let moved = List.find (fun tile -> tile.key = key) (List.nth before source).tiles in
              let count = List.length before in
              let target = max 0 into in
              let dropped = List.length (List.nth before source).tiles = 1 && source <> target in
              let landed = if into >= count then List.length (without key before) else if dropped && source < target then target - 1 else target in
              let expected_at = if into >= count then 0 else min (max 0 at) (List.length (List.filter (fun tile -> tile.key <> key) (List.nth before target).tiles)) in
              without key after = without key before
              && Option.fold ~none:false ~some:(fun group -> List.nth_opt group.tiles expected_at = Some moved && (into < count || group = { name = ""; tiles = [ moved ] })) (List.nth_opt after landed))
            (source_of key before));
      checked "moving apart makes a new group of that tile alone at the index among the groups, every other tile keeps its group and order"
        (with_op (Gen.map2 (fun key at -> (5, [ at ], key)) key (Gen.int_range (-1) 5)))
        print_case
        (fun case ->
          let states = trace case in
          let before = List.nth states (List.length states - 2) and after = final case in
          let key, at = match List.rev case.ops with (_, [ at ], key) :: _ -> (key, at) | _ -> ("", 0) in
          Option.fold ~none:(after = before)
            ~some:(fun source ->
              let moved = List.find (fun tile -> tile.key = key) (List.nth before source).tiles in
              let index = min (max 0 at) (List.length before) in
              let landed = if List.length (List.nth before source).tiles = 1 && source < index then index - 1 else index in
              without key after = without key before && List.nth_opt after landed = Some { name = ""; tiles = [ moved ] })
            (source_of key before));
      checked "a drop spot is nothing only over the dragged tile, else an index among the others, the hovered tile's own when over one; moving there keeps the keys and the group"
        Gen.(quad case (int_range 0 9) (int_range 0 9) (triple (oneof_list [ 4; 6; 8 ]) (int_range (-1) 9) (int_range (-1) 14)))
        (fun (case, _, _, (width, x, y)) -> Printf.sprintf "%s; width %d at (%d, %d)" (print_case case) width x y)
        (fun (case, group_pick, tile_pick, (width, x, y)) ->
          let before = final case in
          before = []
          ||
          let index = group_pick mod List.length before in
          let tiles = (List.nth before index).tiles in
          let dragged = List.nth tiles (tile_pick mod List.length tiles) in
          let under = List.find_opt (fun found -> x >= found.x && x < found.x + found.width && y >= found.y && y < found.y + found.height) (packed width tiles) in
          match Yojson.Safe.Util.to_list (called "spotted" (case_values case @ [ number index; V_string dragged.key; V_tuple [ number width; number x; number y ] ])) with
          | [ found; after ] -> (
              let after = groups_of after in
              let landed at = at >= 0 && at <= List.length tiles - 1 && set after = set before && List.length after = List.length before && List.nth_opt (List.nth after index).tiles at = Some dragged in
              match (found, under) with
              | `String "Nothing", Some hovered -> hovered.tile = dragged
              | `List [ `String "Just"; `Int at ], None -> landed at
              | `List [ `String "Just"; `Int at ], Some hovered -> hovered.tile <> dragged && landed at && List.find_index (( = ) hovered.tile) tiles = Some at
              | _ -> false)
          | _ -> false);
      checked "ungrouping keeps every key and leaves one group fewer when there were two or more; renaming trims and changes only that group's name"
        Gen.(pair case (pair (int_range (-1) 4) names))
        (fun (case, (at, name)) -> Printf.sprintf "%s; at %d name %S" (print_case case) at name)
        (fun (case, (at, name)) ->
          let before = final case in
          let ungrouped = final { case with ops = case.ops @ [ (7, [ at ], "") ] } in
          let renamed = final { case with ops = case.ops @ [ (6, [ at ], name) ] } in
          let count = List.length before in
          let inside = at >= 0 && at < count in
          set ungrouped = set before
          && List.length ungrouped = (if inside && count >= 2 then count - 1 else count)
          && (inside && count >= 2 || ungrouped = before)
          && List.map (fun group -> group.tiles) renamed = List.map (fun group -> group.tiles) before
          && List.map (fun group -> group.name) renamed = List.mapi (fun index group -> if index = at then String.trim name else group.name) before);
      checked "make keeps each key's first occurrence and drops empty groups, and making a mosaic from its own groups gives the same groups" case print_case (fun case ->
          let first =
            snd
              (List.fold_left
                 (fun (seen, kept) (name, tiles) ->
                   let seen, fresh =
                     List.fold_left
                       (fun (seen, fresh) (key, code) -> if List.mem key seen then (seen, fresh) else (key :: seen, fresh @ [ { key; size = List.nth sizes code } ]))
                       (seen, []) tiles
                   in
                   (seen, if fresh = [] then kept else kept @ [ { name; tiles = fresh } ]))
                 ([], []) case.declared)
          in
          List.hd (trace case) = first && groups_of (called "remade" (case_values case)) = final case);
    ]
