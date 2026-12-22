(* The Open a folder sheet's pure readings (shell/src/FolderFacts.elm), interpreted by teagent: the same Elm the shell
   compiles shortens paths to ~ and back, keeps exactly the folders whose names start with what was typed with the
   exact name first, says when something changed in words that only grow older, and splits a folder's code into
   whole shares that add up to 100. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all
let asked_source = In_channel.with_open_bin Sys.argv.(2) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (ago, asked, matching, round, shares, size)";
      "";
      "import FolderFacts";
      "";
      "";
      "round : ( String, String ) -> ( String, String )";
      "round ( home, path ) =";
      "    ( FolderFacts.shown home path, FolderFacts.expanded home (FolderFacts.shown home path) )";
      "";
      "";
      "matching : ( String, List String ) -> List String";
      "matching ( typed, names ) =";
      "    List.map .name (FolderFacts.matching typed (List.map (\\name -> { name = name }) names))";
      "";
      "";
      "asked : String -> String";
      "asked words =";
      "    Maybe.withDefault \"-\" (FolderFacts.asked words)";
      "";
      "";
      "ago : Float -> String";
      "ago seconds =";
      "    FolderFacts.ago seconds 0";
      "";
      "";
      "shares : List ( String, Int ) -> List Int";
      "shares written =";
      "    List.map .share (FolderFacts.shares written)";
      "";
      "";
      "size : Int -> String";
      "size bytes =";
      "    FolderFacts.size bytes";
      "";
    ]

let program, entry =
  let entries = List.map (fun name -> { Value.module_name = "Harness"; name }) [ "ago"; "asked"; "matching"; "round"; "shares"; "size" ] in
  match Lang.compile_modules Lang.Calls.pure [ ("Asked", asked_source); ("FolderFacts", source); ("Harness", harness) ] ~entries with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 2_000_000) modules in
      (program, fun name -> match Interp.lookup program { Value.module_name = "Harness"; name } with Ok (V_closure closure) -> closure | _ -> failwith (name ^ " is not a function"))

let apply name argument =
  match Interp.apply program (entry name) argument with Ok value -> Wire.json value | Error _ -> failwith ("Harness." ^ name ^ " stopped")

let text = function `String text -> text | other -> failwith (Yojson.Safe.to_string other)
let texts = function `List items -> List.map text items | other -> failwith (Yojson.Safe.to_string other)
let ints = function `List items -> List.map (function `Int n -> n | `Float n -> int_of_float n | other -> failwith (Yojson.Safe.to_string other)) items | other -> failwith (Yojson.Safe.to_string other)
let pair = function `List [ a; b ] | `Assoc [ (_, a); (_, b) ] -> (text a, text b) | other -> failwith (Yojson.Safe.to_string other)
let segment = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9'; oneof_list [ '-'; '_'; '.' ] ]) (int_range 1 8))
let folder = Gen.(map (fun parts -> "/" ^ String.concat "/" parts) (list_size (int_range 1 4) segment))
let names = Gen.(list_size (int_range 0 8) (string_size ~gen:(oneof [ char_range 'a' 'e'; char_range 'A' 'C'; oneof_list [ '-' ] ]) (int_range 1 5)))
let path = Gen.(map2 (fun start parts -> start ^ String.concat "/" parts) (oneof_list [ "/"; "~/"; "./"; "../" ]) (list_size (int_range 1 3) (string_size ~gen:(char_range 'a' 'z') (int_range 1 6))))
let sentence = Gen.(list_size (int_range 1 4) (map (fun word -> "z" ^ word) (string_size ~gen:(char_range 'a' 'z') (int_range 2 6))))
let checked name gen print check = Test.make ~name ~count:(Pbt.count 300) ~print gen check

let () =
  Pbt.run
    [
      checked "a bare path, or open and a path, opens the sheet on that path" Gen.(pair path (oneof_list [ ""; "open "; "please open "; "open the folder "; "открой " ]))
        (fun (path, verb) -> verb ^ path)
        (fun (path, verb) -> text (apply "asked" (V_string (verb ^ path))) = path);
      checked "a path inside other words stays the agent's: the sheet does not open" Gen.(pair path sentence)
        (fun (path, words) -> String.concat " " words ^ " in " ^ path)
        (fun (path, words) -> text (apply "asked" (V_string ("fix " ^ String.concat " " words ^ " in " ^ path))) = "-");
      checked "a path under the home folder reads with ~ and expands back to itself" Gen.(pair folder (list_size (int_range 0 3) segment))
        (fun (home, parts) -> home ^ " " ^ String.concat "/" parts)
        (fun (home, parts) ->
          let path = String.concat "/" (home :: parts) in
          let shown, back = pair (apply "round" (V_tuple [ V_string home; V_string path ])) in
          back = path && shown = "~" ^ String.sub path (String.length home) (String.length path - String.length home));
      checked "a path outside the home folder stays as it is" Gen.(pair folder folder) (fun (home, path) -> home ^ " " ^ path) (fun (home, path) ->
          String.starts_with ~prefix:(home ^ "/") path || path = home || fst (pair (apply "round" (V_tuple [ V_string home; V_string path ]))) = path);
      checked "matches are exactly the names that start with what was typed, in any case, the exact name first and none lost or repeated" Gen.(pair (string_size ~gen:(char_range 'a' 'c') (int_range 0 2)) names)
        (fun (typed, names) -> typed ^ " in " ^ String.concat "," names)
        (fun (typed, names) ->
          let found = texts (apply "matching" (V_tuple [ V_string ("~/dev/" ^ typed); V_list (List.map (fun name -> Value.V_string name) names) ])) in
          let wanted = List.filter (fun name -> String.starts_with ~prefix:typed (String.lowercase_ascii name)) names in
          List.sort compare found = List.sort compare wanted
          && (match List.filter (String.equal typed) wanted with [] -> true | exact -> List.filteri (fun at _ -> at < List.length exact) found = exact));
      checked "the words for when something changed never get younger as time passes" Gen.(pair (float_range 0. 4e8) (float_range 0. 4e8)) (fun (a, b) -> Printf.sprintf "%f %f" a b)
        (fun (a, b) ->
          let rank seconds =
            let words = text (apply "ago" (V_number seconds)) in
            let number = Option.value ~default:1 (int_of_string_opt (List.hd (String.split_on_char ' ' words))) in
            let unit = if words = "today" then 0 else if words = "yesterday" then 1 else if String.ends_with ~suffix:"days ago" words then number else if words = "last week" then 7 else if String.ends_with ~suffix:"weeks ago" words then 7 * number else if words = "last month" then 30 else if String.ends_with ~suffix:"months ago" words then 30 * number else if words = "last year" then 365 else 365 * number in
            unit
          in
          let early, late = (Float.min a b, Float.max a b) in
          rank early <= rank late);
      checked "a size in words keeps one decimal and its unit" Gen.(int_range 0 2_000_000_000) string_of_int (fun bytes ->
          let words = text (apply "size" (V_number (float_of_int bytes))) in
          match String.split_on_char ' ' words with
          | [ number; "B" ] -> int_of_string number = bytes
          | [ number; ("KB" | "MB" | "GB") ] -> String.contains number '.' && String.length (List.nth (String.split_on_char '.' number) 1) = 1
          | _ -> false);
      checked "shares are whole percents that add up to 100, and more code never gets a smaller share" Gen.(list_size (int_range 1 6) (int_range 0 100_000)) (fun sizes -> String.concat "," (List.map string_of_int sizes))
        (fun sizes ->
          let got = ints (apply "shares" (V_list (List.mapi (fun at bytes -> Value.V_tuple [ V_string (string_of_int at); V_number (float_of_int bytes) ]) sizes))) in
          let total = List.fold_left ( + ) 0 sizes in
          List.length got = List.length sizes
          && List.for_all (fun share -> share >= 0) got
          && (total = 0 || List.fold_left ( + ) 0 got = 100)
          && List.for_all (fun (a, sa) -> List.for_all (fun (b, sb) -> a <= b || sa >= sb) (List.combine sizes got)) (List.combine sizes got));
    ]
