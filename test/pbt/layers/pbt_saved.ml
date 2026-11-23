(* Save layout as code round trip (docs/os.md §3.6, §19 OS-3): the effective frame of a program with the person's
   arrangement on top (placements, picked tabs, split sizes) equals the effective frame of the program with the saved
   layer over it and no arrangement at all. The arrangement is applied by the shell's own Placement.elm (effective,
   frozen), interpreted by teagent; the layer is the Elm the core writes (Layout.Frame.to_elm), built over a starter
   by the workspace program's library (Layer.program, Layer.withLayout). *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  {elm|module Round exposing (placed, save)

import Placement exposing (Grid, Place, effective, frozen)


save : List String -> List ( String, Place ) -> List ( String, Grid ) -> List ( String, String ) -> List ( ( String, Int ), Int ) -> List ( String, Grid )
save declared placements docks picks sizes =
    let
        find name =
            List.head (List.filterMap (\( found, grid ) -> if found == name then Just grid else Nothing) docks)

        placed =
            effective declared placements { left = find "left", right = find "right", bottom = find "bottom" }

        pick key =
            List.head (List.filterMap (\( found, view ) -> if found == key then Just view else Nothing) picks)

        size key index =
            List.head (List.filterMap (\( ( found, at ), weight ) -> if found == key && at == index then Just weight else Nothing) sizes)
    in
    List.filterMap (\( name, tree ) -> Maybe.map (\found -> ( name, frozen pick size found )) tree) [ ( "left", placed.left ), ( "right", placed.right ), ( "bottom", placed.bottom ) ]


placed declared placements docks =
    let
        find name =
            List.head (List.filterMap (\( found, grid ) -> if found == name then Just grid else Nothing) docks)

        effectively =
            effective declared placements { left = find "left", right = find "right", bottom = find "bottom" }
    in
    List.filterMap (\( name, tree ) -> Maybe.map (\found -> ( name, found )) tree) [ ( "left", effectively.left ), ( "right", effectively.right ), ( "bottom", effectively.bottom ) ]
|elm}

let program, save, placed =
  let entry name = { Value.module_name = "Round"; name } in
  match Lang.compile_modules Lang.Calls.pure [ ("Placement", source); ("Round", harness) ] ~entries:[ entry "save"; entry "placed" ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match (Interp.lookup program (entry "save"), Interp.lookup program (entry "placed")) with
      | Ok (V_closure save), Ok (V_closure placed) -> (program, save, placed)
      | _ -> failwith "Round.save or Round.placed is not a function")

type grid = Stack of string list * string * string list | Split of [ `Across | `Down ] * (int * grid) list

let constructor name arguments = Value.V_constr { constructor = { module_name = "Placement"; name }; arguments }
let strings items = Value.V_list (List.map (fun item -> Value.V_string item) items)

let rec grid_value = function
  | Stack (before, shown, after) -> constructor "Stack" [ strings before; V_string shown; strings after ]
  | Split (axis, parts) ->
      constructor "Split"
        [ constructor (match axis with `Across -> "Across" | `Down -> "Down") []; V_list (List.map (fun (weight, part) -> Value.V_tuple [ V_number (float_of_int weight); grid_value part ]) parts) ]

let rec grid_of_json = function
  | `List [ `String "Stack"; `List before; `String shown; `List after ] ->
      let text = List.map (function `String view -> view | _ -> "?") in
      Stack (text before, shown, text after)
  | `List [ `String "Split"; `String axis; `List parts ] ->
      Split ((if axis = "Down" then `Down else `Across), List.map (function `List [ `Int weight; part ] -> (weight, grid_of_json part) | _ -> (0, Stack ([], "?", []))) parts)
  | other -> failwith ("not a grid: " ^ Yojson.Safe.to_string other)

let applied closure values =
  let next value = function Value.V_closure closure -> Interp.apply program closure value | _ -> Error (`Interp (Interp.Stuck "not a function")) in
  match values with
  | [] -> Error (`Interp (Interp.Stuck "no arguments"))
  | first :: rest -> List.fold_left (fun found value -> Result.bind found (next value)) (Interp.apply program closure first) rest

let saved (docks, declared, placements, picks, sizes) =
  match
    applied save
      [
        strings declared;
        V_list (List.map (fun (view, (key, index)) -> Value.V_tuple [ V_string view; constructor "InStack" [ V_string key; V_number (float_of_int index) ] ]) placements);
        V_list (List.map (fun (name, grid) -> Value.V_tuple [ V_string name; grid_value grid ]) docks);
        V_list (List.map (fun (key, view) -> Value.V_tuple [ V_string key; V_string view ]) picks);
        V_list (List.map (fun ((key, index), weight) -> Value.V_tuple [ V_tuple [ V_string key; V_number (float_of_int index) ]; V_number (float_of_int weight) ]) sizes);
      ]
  with
  | Ok value -> (
      match Wire.json value with
      | `List docks -> List.map (function `List [ `String name; grid ] -> (name, grid_of_json grid) | _ -> failwith "not a dock") docks
      | other -> failwith ("not docks: " ^ Yojson.Safe.to_string other))
  | Error _ -> failwith "Round.save stopped"

(** A dock as the person sees it, from Placement.effective: each stack and split under its key. *)
type tree = Stacked of string * string list * string | Parted of string * (int * tree) list

let rec tree_of = function
  | `List [ `String "Stacked"; `Assoc fields ] ->
      let views key = match List.assoc key fields with `List items -> List.map (function `String view -> view | _ -> "?") items | _ -> [] in
      let text key = match List.assoc key fields with `String value -> value | _ -> "?" in
      Stacked (text "key", views "before" @ (text "shown" :: views "after"), text "shown")
  | `List [ `String "Parted"; `Assoc fields ] ->
      let key = match List.assoc "key" fields with `String value -> value | _ -> "?" in
      Parted (key, match List.assoc "parts" fields with `List parts -> List.map (function `List [ `Int weight; part ] -> (weight, tree_of part) | _ -> (0, Stacked ("?", [], "?"))) parts | _ -> [])
  | other -> failwith ("not a tree: " ^ Yojson.Safe.to_string other)

let seen (docks, declared, placements, _, _) =
  match
    applied placed
      [
        strings declared;
        V_list (List.map (fun (view, (key, index)) -> Value.V_tuple [ V_string view; constructor "InStack" [ V_string key; V_number (float_of_int index) ] ]) placements);
        V_list (List.map (fun (name, grid) -> Value.V_tuple [ V_string name; grid_value grid ]) docks);
      ]
  with
  | Ok value -> ( match Wire.json value with `List docks -> List.map (function `List [ `String name; tree ] -> (name, tree_of tree) | _ -> failwith "not a dock") docks | _ -> [])
  | Error _ -> failwith "Round.placed stopped"

let rec frame_grid = function
  | Stack (before, shown, after) -> Layout.Frame.Stack (before, shown, after)
  | Split (axis, first :: second :: rest) ->
      let part (weight, inner) = (weight, frame_grid inner) in
      Layout.Frame.Split ((match axis with `Across -> Across | `Down -> Down), part first, part second, List.map part rest)
  | Split (_, _) -> failwith "a split of fewer than two parts"

let rec of_frame_grid = function
  | Layout.Frame.Stack (before, shown, after) -> Stack (before, shown, after)
  | Split (axis, first, second, rest) -> Split ((match axis with Across -> `Across | Down -> `Down), List.map (fun (weight, inner) -> (weight, of_frame_grid inner)) (first :: second :: rest))

let libraries =
  [
    ("Action", Widgets.Library.action);
    ("Bus", Widgets.Library.bus);
    ("Widget", Widgets.Library.widget);
    ("Feed", Widgets.Library.feed);
    ("Auto", Widgets.Library.auto);
    ("Desktop", Widgets.Library.desktop);
    ("Layer", Layers.Library.layer);
  ]

let reloaded ~name docks =
  let dock key = { Layout.Frame.grid = Option.map frame_grid (List.assoc_opt key docks); size = 272; shown = Shown } in
  let frame = { Layout.Frame.rail = []; foot = []; left = dock "left"; right = dock "right"; bottom = dock "bottom"; center = Documents [] } in
  let layer_module = Layout.Frame.module_name ~pack:"classic-ide" ~name in
  let base =
    String.concat "\n"
      [
        "module Base exposing (main)";
        "";
        "import Desktop exposing (Center(..), Shown(..))";
        "import Layer";
        "import " ^ layer_module;
        "";
        "";
        "main =";
        "    Layer.program";
        "        { init = ( (), Cmd.none )";
        "        , update = \\_ model -> ( model, Cmd.none )";
        "        , subscriptions = \\_ -> Sub.none";
        "        , desktop =";
        "            \\_ _ ->";
        "                { views = []";
        "                , layouts = [ { name = \"Code\", frame = { rail = [], foot = [], left = { grid = Nothing, size = 1, shown = Hidden }, right = { grid = Nothing, size = 1, shown = Hidden }, bottom = { grid = Nothing, size = 1, shown = Hidden }, center = Documents [] } } ]";
        "                , status = []";
        "                , header = []";
        "                , commands = []";
        "                , keys = []";
        "                , rules = []";
        "                }";
        "        , facts = \\_ -> { core = Layer.unknown, agents = { running = 0, needYou = 0 }, branch = Nothing }";
        "        }";
        "        [ ( \"saved\", " ^ layer_module ^ ".layer ) ]";
        "";
      ]
  in
  let main = { Value.module_name = "Base"; name = "main" } in
  match Lang.compile_modules Lang.Calls.pure (libraries @ [ (layer_module, Layout.Frame.to_elm ~pack:"classic-ide" ~name frame); ("Base", base) ]) ~entries:[ main ] with
  | Error report -> Error report
  | Ok compiled -> (
      match Result.map Wire.json (Result.bind (Live.started (Interp.load ~budget:(Each 5_000_000) compiled) main) (fun (live, _) -> Live.drawn live)) with
      | Error _ -> Error "the desktop did not draw"
      | Ok json -> (
          match Layers.Desktop.of_wire json with
          | Error _ -> Error "not a desktop"
          | Ok desktop -> Ok desktop))

let rec stack_keys prefix = function Stack _ -> [ prefix ] | Split (_, parts) -> List.concat (List.mapi (fun index (_, part) -> stack_keys (prefix ^ "/" ^ string_of_int index) part) parts)
let rec split_keys prefix = function Stack _ -> [] | Split (_, parts) -> (prefix, List.length parts) :: List.concat (List.mapi (fun index (_, part) -> split_keys (prefix ^ "/" ^ string_of_int index) part) parts)
let rec views = function Stack (before, shown, after) -> before @ (shown :: after) | Split (_, parts) -> List.concat_map (fun (_, part) -> views part) parts

let case =
  Gen.(
    let shape =
      sized_size (int_range 0 2)
      @@ fix (fun shape depth ->
             if depth = 0 then map (fun size -> `Stack size) (int_range 1 3)
             else oneof [ map (fun size -> `Stack size) (int_range 1 3); map2 (fun axis parts -> `Split (axis, parts)) (oneof_list [ `Across; `Down ]) (list_size (int_range 2 3) (pair (int_range 1 5) (shape (depth - 1)))) ])
    in
    list_size (int_range 1 3) (pair (oneof_list [ "left"; "right"; "bottom" ]) shape) >>= fun docks ->
    let docks = List.sort_uniq (fun (a, _) (b, _) -> compare a b) docks in
    let counter = ref 0 in
    let next () =
      incr counter;
      Printf.sprintf "v%d" !counter
    in
    let rec number = function
      | `Stack size ->
          let named = List.init size (fun _ -> next ()) in
          Stack ([], List.hd named, List.tl named)
      | `Split (axis, parts) -> Split (axis, List.map (fun (weight, part) -> (weight, number part)) parts)
    in
    let docks = List.map (fun (name, shape) -> (name, number shape)) docks in
    let declared = List.concat_map (fun (_, grid) -> views grid) docks in
    let stacks = List.concat_map (fun (name, grid) -> stack_keys name grid) docks @ [ "left"; "right"; "bottom" ] in
    let splits = List.concat_map (fun (name, grid) -> split_keys name grid) docks in
    let sized = match splits with [] -> pure [] | _ -> list_size (int_range 0 3) (oneof_list splits >>= fun (key, parts) -> map2 (fun index weight -> ((key, index), weight)) (int_range 0 (parts - 1)) (int_range 1 600)) in
    map4
      (fun placements picks sizes name -> ((docks, declared, placements, picks, sizes), name))
      (list_size (int_range 0 4) (pair (oneof_list declared) (pair (oneof_list stacks) (int_range 0 3))))
      (list_size (int_range 0 3) (pair (oneof_list stacks) (oneof_list declared)))
      sized
      (oneof_list [ "Code"; "Focus"; "My review" ]))

let print ((docks, _, placements, picks, sizes), name) =
  let rec grid = function
    | Stack (before, shown, after) -> Printf.sprintf "Stack %s" (String.concat "," (before @ (("*" ^ shown) :: after)))
    | Split (axis, parts) -> Printf.sprintf "Split %s [%s]" (match axis with `Across -> "Across" | `Down -> "Down") (String.concat "; " (List.map (fun (w, part) -> Printf.sprintf "%d:%s" w (grid part)) parts))
  in
  Printf.sprintf "%S: docks %s; placed %s; picks %s; sizes %s" name
    (String.concat " | " (List.map (fun (name, g) -> name ^ "=" ^ grid g) docks))
    (String.concat ", " (List.map (fun (view, (key, index)) -> Printf.sprintf "%s→%s@%d" view key index) placements))
    (String.concat ", " (List.map (fun (key, view) -> key ^ ":" ^ view) picks))
    (String.concat ", " (List.map (fun ((key, index), weight) -> Printf.sprintf "%s#%d=%d" key index weight) sizes))

let () =
  Pbt.run
    [
      Test.make ~name:"the saved frame shows each stack's picked tab and each split at the sizes the person left, as the arrangement did"
        ~count:(Pbt.count 300) ~print case
        (fun (((_, _, _, picks, sizes) as arranged), _) ->
          let rec agrees tree grid =
            match (tree, grid) with
            | Stacked (key, views, shown), Stack (before, front, after) ->
                before @ (front :: after) = views
                && front = Option.value ~default:shown (Option.bind (List.assoc_opt key picks) (fun picked -> if List.mem picked views then Some picked else None))
            | Parted (key, parts), Split (_, frozen) ->
                List.length parts = List.length frozen
                && List.for_all2
                     (fun (index, (weight, part)) (saved, inner) -> saved = max 1 (Option.value ~default:weight (List.assoc_opt (key, index) sizes)) && agrees part inner)
                     (List.mapi (fun index part -> (index, part)) parts)
                     frozen
            | _ -> false
          in
          let frozen = saved arranged in
          let trees = seen arranged in
          List.map fst trees = List.map fst frozen && List.for_all2 (fun (_, tree) (_, grid) -> agrees tree grid) trees frozen);
      Test.make ~name:"the saved layer with no arrangement shows what the program with the arrangement showed" ~count:(Pbt.count 40) ~print case
        (fun (((_, declared, _, _, _) as arranged), name) ->
          let frozen = saved arranged in
          match reloaded ~name frozen with
          | Error report -> Test.fail_reportf "the saved layer did not build: %s" report
          | Ok desktop -> (
              match List.assoc_opt name desktop.layouts with
              | None -> Test.fail_reportf "no layout %S" name
              | Some frame ->
                  let docks = List.filter_map (fun (key, (dock : Layout.Frame.dock)) -> Option.map (fun grid -> (key, of_frame_grid grid)) dock.grid) [ ("left", frame.left); ("right", frame.right); ("bottom", frame.bottom) ] in
                  saved (docks, declared, [], [], []) = frozen && List.length desktop.layouts = if name = "Code" then 1 else 2));
    ]
