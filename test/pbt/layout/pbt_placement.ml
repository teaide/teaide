(* The shell's own placement module (shell/src/Placement.elm), interpreted by teagent: the same Elm the compositor
   compiles decides where the person's placements put a pack's views. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (holds, run)";
      "";
      "import Placement exposing (Grid, Place, Placed, effective, holding)";
      "";
      "";
      "run : List String -> List ( String, Place ) -> List ( String, Grid ) -> Placed";
      "run declared placements docks =";
      "    let";
      "        find name =";
      "            List.head (List.filterMap (\\( found, grid ) -> if found == name then Just grid else Nothing) docks)";
      "    in";
      "    effective declared placements { left = find \"left\", right = find \"right\", bottom = find \"bottom\" }";
      "";
      "";
      "holds : List String -> List ( String, Place ) -> List ( String, Grid ) -> List String -> Maybe String";
      "holds declared placements docks views =";
      "    Maybe.map .key (Maybe.andThen (holding views) (run declared placements docks).left)";
      "";
    ]

let program, run, holds =
  let entry name = { Value.module_name = "Harness"; name } in
  match Lang.compile_modules Lang.Calls.pure [ ("Placement", source); ("Harness", harness) ] ~entries:[ entry "run"; entry "holds" ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match (Interp.lookup program (entry "run"), Interp.lookup program (entry "holds")) with
      | Ok (V_closure run), Ok (V_closure holds) -> (program, run, holds)
      | _ -> failwith "Harness.run or Harness.holds is not a function")

(** A dock's arrangement as the program declares it, before its views are numbered. *)
type shape = Stack of int | Split of [ `Across | `Down ] * (int * shape) list

type place = In_stack of string * int | Floating of int * int * int * int

let constructor name arguments = Value.V_constr { constructor = { module_name = "Placement"; name }; arguments }

let rec grid_value = function
  | `Stack (before, shown, after) ->
      constructor "Stack" [ V_list (List.map (fun view -> Value.V_string view) before); V_string shown; V_list (List.map (fun view -> Value.V_string view) after) ]
  | `Split (axis, parts) ->
      constructor "Split"
        [ constructor (match axis with `Across -> "Across" | `Down -> "Down") []; V_list (List.map (fun (weight, part) -> Value.V_tuple [ V_number (float_of_int weight); grid_value part ]) parts) ]

let place_value = function
  | In_stack (key, index) -> constructor "InStack" [ V_string key; V_number (float_of_int index) ]
  | Floating (x, y, width, height) ->
      constructor "Floating"
        [ V_record [ ("height", V_number (float_of_int height)); ("width", V_number (float_of_int width)); ("x", V_number (float_of_int x)); ("y", V_number (float_of_int y)) ] ]

let shape =
  Gen.(
    sized_size (int_range 0 3)
    @@ fix (fun shape depth ->
           if depth = 0 then map (fun size -> Stack size) (int_range 1 3)
           else
             oneof
               [
                 map (fun size -> Stack size) (int_range 1 3);
                 map2 (fun axis parts -> Split (axis, parts)) (oneof_list [ `Across; `Down ]) (list_size (int_range 2 3) (pair (int_range 1 5) (shape (depth - 1))));
               ]))

let rec stack_keys prefix = function
  | `Stack _ -> [ prefix ]
  | `Split (_, parts) -> List.concat (List.mapi (fun index (_, part) -> stack_keys (prefix ^ "/" ^ string_of_int index) part) parts)

(** The docks the program declares (some empty), how many views they number, the views it declares, and the person's placements. *)
let case =
  Gen.(
    list_size (int_range 0 3) (pair (oneof_list [ "left"; "right"; "bottom" ]) shape) >>= fun docks ->
    let docks = List.sort_uniq (fun (a, _) (b, _) -> compare a b) docks in
    let numbered shapes =
      let counter = ref 0 in
      let next () =
        incr counter;
        Printf.sprintf "v%d" !counter
      in
      let rec number = function
        | Stack size ->
            let views = List.init (max 1 size) (fun _ -> next ()) in
            `Stack ([], List.hd views, List.tl views)
        | Split (axis, parts) -> `Split (axis, List.map (fun (weight, part) -> (weight, number part)) parts)
      in
      let docks = List.map (fun (name, shape) -> (name, number shape)) shapes in
      (docks, !counter)
    in
    let numbered_docks, count = numbered docks in
    let stacks = List.concat_map (fun (name, grid) -> stack_keys name grid) numbered_docks @ [ "left"; "right"; "bottom"; "gone/3" ] in
    let views = List.init (count + 2) (fun index -> Printf.sprintf "v%d" (index + 1)) in
    let place = oneof [ map2 (fun key index -> In_stack (key, index)) (oneof_list stacks) (int_range 0 4); map4 (fun x y w h -> Floating (x, y, w, h)) (int_range 0 800) (int_range 0 600) (int_range 100 600) (int_range 100 400) ] in
    map2
      (fun undeclared placements -> (numbered_docks, List.filter (fun view -> view <> undeclared) views, placements))
      (oneof_list ("none" :: views))
      (list_size (int_range 0 6) (pair (oneof_list (views @ [ "unknown" ])) place)))

let print (docks, declared, placements) =
  let rec grid = function
    | `Stack (before, shown, after) -> Printf.sprintf "Stack %s" (String.concat "," (before @ (shown :: after)))
    | `Split (axis, parts) -> Printf.sprintf "Split %s [%s]" (match axis with `Across -> "Across" | `Down -> "Down") (String.concat "; " (List.map (fun (w, part) -> Printf.sprintf "%d:%s" w (grid part)) parts))
  in
  Printf.sprintf "docks %s; declared %s; placed %s"
    (String.concat " | " (List.map (fun (name, g) -> name ^ "=" ^ grid g) docks))
    (String.concat "," declared)
    (String.concat ", " (List.map (fun (view, place) -> view ^ "→" ^ match place with In_stack (key, index) -> Printf.sprintf "%s@%d" key index | Floating _ -> "floating") placements))

let applied value = function Value.V_closure closure -> Interp.apply program closure value | _ -> Error (`Interp (Interp.Stuck "not a function"))

let declared_in closure (docks, declared, placements) =
  Result.bind (Interp.apply program closure (V_list (List.map (fun view -> Value.V_string view) declared))) (fun partial ->
      Result.bind (applied (V_list (List.map (fun (view, place) -> Value.V_tuple [ V_string view; place_value place ]) placements)) partial) (fun partial ->
          applied (V_list (List.map (fun (name, grid) -> Value.V_tuple [ V_string name; grid_value grid ]) docks)) partial))

let placed case = Result.map Wire.json (declared_in run case)

let held case views =
  Result.map Wire.json (Result.bind (declared_in holds case) (applied (V_list (List.map (fun view -> Value.V_string view) views))))

(** A tree as the module answers it: each node under its key. *)
type tree = Parted of string * string * (int * tree) list | Stacked of string * string list * string

let rec tree_of = function
  | `List [ `String "Stacked"; `Assoc fields ] ->
      let views key = match List.assoc key fields with `List items -> List.map (function `String view -> view | _ -> "?") items | _ -> [] in
      let text key = match List.assoc key fields with `String value -> value | _ -> "?" in
      Stacked (text "key", views "before" @ (text "shown" :: views "after"), text "shown")
  | `List [ `String "Parted"; `Assoc fields ] ->
      let text key = match List.assoc key fields with `String value -> value | _ -> "?" in
      Parted
        ( text "key",
          text "axis",
          match List.assoc "parts" fields with
          | `List parts -> List.map (function `List [ `Int weight; part ] -> (weight, tree_of part) | _ -> (0, Stacked ("?", [], "?"))) parts
          | _ -> [] )
  | other -> failwith ("not a tree: " ^ Yojson.Safe.to_string other)

let docks_of json =
  List.filter_map
    (fun name -> match Yojson.Safe.Util.member name json with `List [ `String "Just"; tree ] -> Some (name, tree_of tree) | _ -> None)
    [ "left"; "right"; "bottom" ]

let floating_of json = match Yojson.Safe.Util.member "floating" json with `List items -> List.map (function `List [ `String view; _ ] -> view | _ -> "?") items | _ -> []
let rec views_of = function Stacked (_, views, _) -> views | Parted (_, _, parts) -> List.concat_map (fun (_, part) -> views_of part) parts
let rec stacks_of = function Stacked (key, views, _) -> [ (key, views) ] | Parted (_, _, parts) -> List.concat_map (fun (_, part) -> stacks_of part) parts

let rec well_formed = function
  | Stacked (_, views, shown) -> views <> [] && List.mem shown views
  | Parted (_, _, parts) ->
      List.length parts >= 2
      && List.for_all (fun (weight, part) -> weight >= 1 && well_formed part) parts

let rec program_views = function `Stack (before, shown, after) -> before @ (shown :: after) | `Split (_, parts) -> List.concat_map (fun (_, part) -> program_views part) parts

let resolves (docks, declared, _) view place =
  List.mem view declared
  &&
  match place with
  | Floating _ -> true
  | In_stack (key, _) -> List.mem key [ "left"; "right"; "bottom" ] || List.exists (fun (name, grid) -> List.mem key (stack_keys name grid)) docks

let checked name check = Test.make ~name ~count:(Pbt.count 300) ~print case (fun case -> match placed case with Ok json -> check case json | Error _ -> Test.fail_report "the module stopped")

(** A case and the views of a rail, some of them declared, some not. *)
let railed = Gen.(case >>= fun ((_, declared, _) as case) -> map (fun rail -> (case, rail)) (list_size (int_range 0 3) (oneof_list ("unknown" :: declared))))

let print_railed (case, rail) = Printf.sprintf "%s; rail %s" (print case) (String.concat "," rail)

let () =
  Pbt.run
    [
      checked "placements keep every view exactly once: the program's views and the placed ones, in a stack or floating" (fun ((docks, _, placements) as case) json ->
          let shown = List.concat_map (fun (_, tree) -> views_of tree) (docks_of json) @ floating_of json in
          let last = List.fold_left (fun found (view, place) -> if List.mem_assoc view found then found else (view, place) :: found) [] (List.rev placements) in
          let expected =
            List.sort_uniq compare (List.concat_map (fun (_, grid) -> program_views grid) docks @ List.filter_map (fun (view, place) -> if resolves case view place then Some view else None) last)
          in
          List.sort compare shown = expected);
      checked "every stack shows one of its views, and every split has two parts or more of positive weight"
        (fun _ json -> List.for_all (fun (_, tree) -> well_formed tree) (docks_of json));
      checked "with no placements the docks are the program's, each stack under the key of its place" (fun (docks, declared, _) _ ->
          match placed (docks, declared, []) with
          | Error _ -> false
          | Ok json ->
              floating_of json = []
              && List.for_all
                   (fun (name, grid) ->
                     match List.assoc_opt name (docks_of json) with
                     | None -> false
                     | Some tree ->
                         let rec same grid tree =
                           match (grid, tree) with
                           | `Stack (before, shown, after), Stacked (_, views, front) -> views = before @ (shown :: after) && front = shown
                           | `Split (_, parts), Parted (_, _, placed) -> List.length parts = List.length placed && List.for_all2 (fun (w, g) (v, t) -> max 1 w = v && same g t) parts placed
                           | _ -> false
                         in
                         same grid tree)
                   docks
              && List.length (docks_of json) = List.length docks);
      checked "a view placed into a stack the program has lands in that stack; the latest placement of a view wins" (fun ((_, _, placements) as case) json ->
          let last = List.fold_left (fun found (view, place) -> if List.mem_assoc view found then found else (view, place) :: found) [] (List.rev placements) in
          let stacks = List.concat_map (fun (_, tree) -> stacks_of tree) (docks_of json) in
          List.for_all
            (fun (view, place) ->
              (not (resolves case view place))
              ||
              match place with
              | Floating _ -> List.mem view (floating_of json)
              | In_stack (key, _) when List.mem_assoc key stacks -> List.mem view (List.assoc key stacks)
              | In_stack _ -> List.exists (fun (_, views) -> List.mem view views) stacks)
            last);
      Test.make ~name:"the rail's stack in the left dock is the first stack, in reading order, holding a view of the rail, and none when no stack does"
        ~count:(Pbt.count 300) ~print:print_railed railed (fun (case, rail) ->
          match (placed case, held case rail) with
          | Ok json, Ok answer ->
              let expected =
                Option.bind (List.assoc_opt "left" (docks_of json)) (fun tree ->
                    List.find_map (fun (key, views) -> if List.exists (fun view -> List.mem view rail) views then Some key else None) (stacks_of tree))
              in
              let got = match answer with `List [ `String "Just"; `String key ] -> Some key | _ -> None in
              got = expected
          | _ -> Test.fail_report "the module stopped");
    ]
