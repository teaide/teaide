(* The shell's home pages (shell/src/Springboard.elm), interpreted by teagent: the same Elm the compositor compiles
   builds a page only within its cells, agrees with the core's page (Layout.Frame.Page), flows widgets onto full pages,
   draws a page on two, three or four columns with every widget once, inside and apart, shows a page on a phone on
   screens of two columns that never go past three rows, and applies a person's home edits (Chrome.home): the widgets
   taken off are gone, the ones put on are there once, and no page goes over its cells. Page 1 is a page of its own or
   the first screen of widgets: the page shown is always one the strip has, a turn comes back as itself, and when page 1
   comes or goes the person stays on the same screen. *)
open QCheck2

let mosaic = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all
let springboard = In_channel.with_open_bin Sys.argv.(2) In_channel.input_all

let harness =
  {elm|module Harness exposing (drawn, editedOf, pageOf, pagedOf, pocketedOf, shownOf, turnedOf, wholeOf)

import Mosaic
import Springboard exposing (Columns(..), Opening(..), Screen(..))


opened : Int -> Opening
opened code =
    if code == 0 then
        OwnPage

    else
        FirstScreen


turnedOf : Int -> Int -> Int
turnedOf code index =
    Springboard.turned (opened code) index


shownOf : Int -> Int -> Int -> Int
shownOf code count kept =
    Springboard.shown (opened code) count kept


sized : Int -> Mosaic.Size
sized code =
    case modBy 4 code of
        0 ->
            Mosaic.Small

        1 ->
            Mosaic.Medium

        2 ->
            Mosaic.Wide

        _ ->
            Mosaic.Large


tilesOf : List Int -> List Mosaic.Tile
tilesOf codes =
    List.indexedMap (\index code -> { key = String.fromInt index, size = sized code }) codes


pageOf : List Int -> Maybe (List Mosaic.Tile)
pageOf codes =
    Maybe.map Springboard.tiles (Springboard.page (tilesOf codes))


pagedOf : List Int -> List (List Mosaic.Tile)
pagedOf codes =
    List.map Springboard.tiles (Springboard.paged (tilesOf codes))


editedOf : List Int -> List String -> List ( String, Int ) -> List (List Mosaic.Tile)
editedOf codes hidden added =
    List.map Springboard.tiles
        (Springboard.edited
            { hidden = hidden, added = List.map (\( key, code ) -> { key = key, size = sized code }) added }
            (Springboard.paged (tilesOf codes))
        )


drawn : Int -> List Int -> List (List Springboard.Placed)
drawn columns codes =
    List.map (Springboard.place (Columns columns)) (Springboard.paged (tilesOf codes))


pocketedOf : List Int -> List (List Springboard.Placed)
pocketedOf codes =
    List.map (Springboard.place (Columns 2)) (List.concatMap (Springboard.screens Pocketed) (Springboard.paged (tilesOf codes)))


wholeOf : List Int -> List (List Springboard.Placed)
wholeOf codes =
    List.map (Springboard.place (Columns 4)) (List.concatMap (Springboard.screens Whole) (Springboard.paged (tilesOf codes)))
|elm}

let program, entries =
  let entry name = { Value.module_name = "Harness"; name } in
  let names = [ "pageOf"; "pagedOf"; "editedOf"; "drawn"; "pocketedOf"; "wholeOf"; "turnedOf"; "shownOf" ] in
  match Lang.compile_modules Lang.Calls.pure [ ("Mosaic", mosaic); ("Springboard", springboard); ("Harness", harness) ] ~entries:(List.map entry names) with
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

let codes_value codes = Value.V_list (List.map (fun code -> Value.V_number (float_of_int code)) codes)
let sizes = [| Layout.Frame.Small; Medium; Wide; Large |]
let names = [| "Small"; "Medium"; "Wide"; "Large" |]
let pinned codes = List.mapi (fun index code -> { Layout.Frame.pin = View_pin (string_of_int index); size = sizes.(code) }) codes
let tiles_json codes = `List (List.mapi (fun index code -> `Assoc [ ("key", `String (string_of_int index)); ("size", `String names.(code)) ]) codes)
let footprint = function "Small" -> (1, 1) | "Medium" -> (1, 2) | "Wide" -> (2, 1) | _ -> (2, 2)
let codes = Gen.(list_size (int_range 0 16) (int_range 0 3))
let print = Print.(list int)

let edits =
  Gen.(
    triple codes
      (list_size (int_range 0 8) (int_range 0 15))
      (list_size (int_range 0 8) (pair (option (int_range 0 15)) (int_range 0 3))))

let number value = Value.V_number (float_of_int value)
let whole = function `Int value -> value | `Float value -> int_of_float value | other -> failwith (Yojson.Safe.to_string other)
let turned opening index = whole (called "turnedOf" [ number opening; number index ])
let shown opening count kept = whole (called "shownOf" [ number opening; number count; number kept ])
let own_page = 0
let first_screen = 1
let strip = Gen.(pair (int_range 0 12) (int_range (-3) 20))
let print_strip = Print.(pair int int)
let print_edits = Print.(triple (list int) (list int) (list (pair (option int) int)))

let () =
  Pbt.run
    [
      Test.make ~name:"Springboard.page keeps and refuses exactly what the core's page does" ~count:(Pbt.count 500) ~print codes (fun codes ->
          called "pageOf" [ codes_value codes ]
          = Option.fold ~none:(`String "Nothing") ~some:(fun _ -> `List [ `String "Just"; tiles_json codes ]) (Layout.Frame.Page.of_pinned (pinned codes)));
      Test.make ~name:"Springboard.paged keeps every widget once in order, on pages the core accepts, each full before the next" ~count:(Pbt.count 300) ~print codes (fun codes ->
          match called "pagedOf" [ codes_value codes ] with
          | `List pages ->
              let keys page = List.map (fun tile -> int_of_string Yojson.Safe.Util.(to_string (member "key" tile))) (Yojson.Safe.Util.to_list page) in
              let pages = List.map keys pages in
              List.concat pages = List.init (List.length codes) Fun.id
              && List.for_all (fun page -> page <> [] && Option.is_some (Layout.Frame.Page.of_pinned (pinned (List.map (List.nth codes) page)))) pages
              && fst
                   (List.fold_left
                      (fun (fine, before) page ->
                        ( fine && Option.fold ~none:true ~some:(fun before -> Option.is_none (Layout.Frame.Page.of_pinned (pinned (List.map (List.nth codes) (before @ [ List.hd page ]))))) before,
                          Some page ))
                      (true, None) pages)
          | _ -> false);
      Test.make ~name:"the home edits take off the hidden widgets, put on the added ones once, and keep every page within its cells"
        ~count:(Pbt.count 300) ~print:print_edits edits (fun (codes, hidden, added) ->
          let declared = List.init (List.length codes) string_of_int in
          let hidden = List.filter (fun key -> List.mem key declared) (List.map string_of_int hidden) in
          let added =
            List.mapi (fun index (existing, code) -> ((match existing with Some at when at < List.length codes -> string_of_int at | _ -> "added" ^ string_of_int index), code)) added
            |> List.fold_left (fun kept (key, code) -> if List.mem_assoc key kept then kept else kept @ [ (key, code) ]) []
          in
          let kept = List.filter (fun key -> not (List.mem key hidden)) declared in
          let size_of key = if List.mem key kept then List.nth codes (int_of_string key) else List.assoc key added in
          match
            called "editedOf"
              [ codes_value codes; Value.V_list (List.map (fun key -> Value.V_string key) hidden); Value.V_list (List.map (fun (key, code) -> Value.V_tuple [ Value.V_string key; Value.V_number (float_of_int code) ]) added) ]
          with
          | `List pages ->
              let pages = List.map (fun page -> List.map (fun tile -> Yojson.Safe.Util.(to_string (member "key" tile))) (Yojson.Safe.Util.to_list page)) pages in
              let shown = List.concat pages in
              let expected = kept @ List.filter (fun key -> not (List.mem key kept)) (List.map fst added) in
              List.sort compare shown = List.sort compare expected
              && List.length shown = List.length (List.sort_uniq compare shown)
              && List.for_all (fun key -> not (List.mem key hidden) || List.mem_assoc key added) shown
              && List.for_all
                   (fun page ->
                     page <> []
                     && Option.is_some
                          (Layout.Frame.Page.of_pinned (List.map (fun key -> { Layout.Frame.pin = View_pin key; size = sizes.(size_of key) }) page)))
                   pages
          | _ -> false);
      Test.make ~name:"a page draws on 2, 3 and 4 columns with each widget once, in order, at its size, inside and apart; on 4 it stays within 3 rows"
        ~count:(Pbt.count 200) ~print codes (fun codes ->
          List.for_all
            (fun columns ->
              match called "drawn" [ Value.V_number (float_of_int columns); codes_value codes ] with
              | `List pages ->
                  let placed =
                    List.map
                      (fun page ->
                        List.map
                          (fun item ->
                            let field name = Yojson.Safe.Util.(to_int (member name item)) in
                            (Yojson.Safe.Util.(to_string (member "key" item)), Yojson.Safe.Util.(to_string (member "size" item)), field "x", field "y", field "width", field "height"))
                          (Yojson.Safe.Util.to_list page))
                      pages
                  in
                  let apart (_, _, ax, ay, aw, ah) (_, _, bx, by, bw, bh) = ax + aw <= bx || bx + bw <= ax || ay + ah <= by || by + bh <= ay in
                  let rec pairwise = function [] -> true | first :: rest -> List.for_all (apart first) rest && pairwise rest in
                  List.concat_map (List.map (fun (key, _, _, _, _, _) -> int_of_string key)) placed = List.init (List.length codes) Fun.id
                  && List.for_all
                       (fun page ->
                         pairwise page
                         && List.for_all
                              (fun (key, size, x, y, width, height) ->
                                size = names.(List.nth codes (int_of_string key))
                                && (width, height) = footprint size
                                && x >= 0 && y >= 0
                                && x + width <= columns
                                && (columns <> 4 || y + height <= 3))
                              page)
                       placed
              | _ -> false)
            [ 2; 3; 4 ]);
      Test.make ~name:"a phone shows each page on screens of two columns within three rows, every widget once and in order; a computer shows the pages whole"
        ~count:(Pbt.count 200) ~print codes (fun codes ->
          let screens shown =
            match called shown [ codes_value codes ] with
            | `List screens ->
                List.map
                  (fun screen ->
                    List.map
                      (fun item ->
                        let field name = Yojson.Safe.Util.(to_int (member name item)) in
                        (int_of_string Yojson.Safe.Util.(to_string (member "key" item)), field "x", field "y", field "width", field "height"))
                      (Yojson.Safe.Util.to_list screen))
                  screens
            | _ -> []
          in
          let pages = match called "pagedOf" [ codes_value codes ] with `List pages -> List.length pages | _ -> -1 in
          let pocketed = screens "pocketedOf" in
          List.concat_map (List.map (fun (key, _, _, _, _) -> key)) pocketed = List.init (List.length codes) Fun.id
          && List.for_all (fun screen -> screen <> [] && List.for_all (fun (_, x, y, width, height) -> x >= 0 && y >= 0 && x + width <= 2 && y + height <= 3) screen) pocketed
          && List.length pocketed >= pages
          && List.length (screens "wholeOf") = pages);
      Test.make ~name:"page 1 and the screens: the page shown is one the strip has, and a turn to any page comes back as itself"
        ~count:(Pbt.count 200) ~print:print_strip strip (fun (count, kept) ->
          List.for_all
            (fun (opening, pages) ->
              pages = 0
              || (let at = shown opening count kept in
                  at >= 0 && at < pages && List.for_all (fun index -> shown opening count (turned opening index) = index) (List.init pages Fun.id)))
            [ (own_page, count + 1); (first_screen, count) ]);
      Test.make ~name:"when page 1 comes or goes, the person stays on page 1 or on the same screen of widgets"
        ~count:(Pbt.count 200) ~print:print_strip strip (fun (count, _) ->
          List.for_all
            (fun index -> shown own_page count (turned first_screen index) = if index = 0 then 0 else index + 1)
            (List.init count Fun.id)
          && List.for_all
               (fun index -> shown first_screen count (turned own_page index) = max 0 (index - 1))
               (List.init (count + 1) Fun.id));
    ]
