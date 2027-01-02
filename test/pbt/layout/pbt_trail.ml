(* The editor surface's way back to the chat (shell/src/Trail.elm) and the hunks j and k walk (shell/src/Unified.elm),
   interpreted by teagent: Esc from any view reaches the chat in as many steps as views were opened, File | Diff never
   adds a step, j and k stay on a hunk, and a file's hunks turn its old text into its new one. *)
open QCheck2

let trail_source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all
let unified_source = In_channel.with_open_bin Sys.argv.(2) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (escapes, hunked, opened, stepped)";
      "";
      "import Trail exposing (Shown(..), Step(..), Trail)";
      "import Unified";
      "";
      "";
      "shown : Int -> Shown";
      "shown n =";
      "    if modBy 2 n == 0 then";
      "        DiffOf { diff = \"d\" ++ String.fromInt (n // 4), path = String.fromInt (n // 2) }";
      "";
      "    else";
      "        FileAt { path = String.fromInt (n // 2), line = n }";
      "";
      "";
      "walked : List ( String, Int ) -> Maybe Trail";
      "walked ops =";
      "    List.foldl";
      "        (\\( op, n ) now ->";
      "            case ( op, now ) of";
      "                ( \"go\", Just trail ) -> Just (Trail.go (shown n) trail)";
      "                ( \"go\", Nothing ) -> Just (Trail.start (shown n))";
      "                ( \"swap\", Just trail ) -> Just (Trail.swap (shown n) trail)";
      "                ( \"back\", Just trail ) -> Trail.back trail";
      "                _ -> now";
      "        )";
      "        Nothing";
      "        ops";
      "";
      "";
      "opened : List ( String, Int ) -> List Int";
      "opened ops =";
      "    List.map (\\count -> Maybe.withDefault 0 (Maybe.map Trail.depth (walked (List.take count ops)))) (List.range 1 (List.length ops))";
      "";
      "";
      "escapes : List ( String, Int ) -> Int";
      "escapes ops =";
      "    let";
      "        esc trail count =";
      "            case Trail.back trail of";
      "                Just before -> esc before (count + 1)";
      "                Nothing -> count + 1";
      "    in";
      "    Maybe.withDefault 0 (Maybe.map (\\trail -> esc trail 0) (walked ops))";
      "";
      "";
      "stepped : ( Int, Int, List Int ) -> List Int";
      "stepped ( count, from, moves ) =";
      "    List.drop 1";
      "        (List.reverse";
      "            (List.foldl";
      "                (\\move seen ->";
      "                    case seen of";
      "                        at :: _ -> Trail.step (if move > 0 then Down else Up) count at :: seen";
      "                        [] -> seen";
      "                )";
      "                [ from ]";
      "                moves";
      "            )";
      "        )";
      "";
      "";
      "hunked : ( String, String ) -> ( ( Int, Int ), List ( ( Int, Int, Int ), ( Int, List String ) ) )";
      "hunked ( before, after ) =";
      "    let";
      "        counted = Unified.counts before after";
      "";
      "        line found =";
      "            case found of";
      "                Unified.Same a b text -> \"=\" ++ String.fromInt a ++ \",\" ++ String.fromInt b ++ \",\" ++ text";
      "                Unified.Gone a text -> \"-\" ++ String.fromInt a ++ \",,\" ++ text";
      "                Unified.Came b text -> \"+,\" ++ String.fromInt b ++ \",\" ++ text";
      "    in";
      "    ( ( counted.added, counted.removed )";
      "    , List.map (\\hunk -> ( ( hunk.old, hunk.oldCount, hunk.new ), ( hunk.newCount, List.map line hunk.lines ) )) (Unified.hunks before after)";
      "    )";
      "";
    ]

let program, entries =
  let names = [ "opened"; "escapes"; "stepped"; "hunked" ] in
  let wanted = List.map (fun name -> { Value.module_name = "Harness"; name }) names in
  match Lang.compile_modules Lang.Calls.pure [ ("Trail", trail_source); ("Unified", unified_source); ("Harness", harness) ] ~entries:wanted with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 50_000_000) modules in
      ( program,
        List.map
          (fun entry ->
            match Interp.lookup program entry with
            | Ok (V_closure closure) -> (entry.Value.name, closure)
            | _ -> failwith ("Harness." ^ entry.Value.name ^ " is not a function"))
          wanted )

let call name argument =
  match Result.map Wire.json (Interp.apply program (List.assoc name entries) argument) with
  | Ok json -> json
  | Error _ -> failwith ("Harness." ^ name ^ " stopped")

(** What the person does with the surface: open a view (an edited line, a file in the tree, a search hit, a line of a diff), flip File | Diff in place, or press Esc. *)
type op = Go of int | Swap of int | Back

let ops_value ops =
  Value.V_list
    (List.map
       (fun op ->
         let name, n = match op with Go n -> ("go", n) | Swap n -> ("swap", n) | Back -> ("back", 0) in
         Value.V_tuple [ V_string name; V_number (float_of_int n) ])
       ops)

let ints = function `List items -> List.map (function `Int n -> n | other -> failwith (Yojson.Safe.to_string other)) items | other -> failwith (Yojson.Safe.to_string other)
let int = function `Int n -> n | other -> failwith (Yojson.Safe.to_string other)

let modelled ops =
  let shown n = (n mod 2, (if n mod 2 = 0 then n / 4 else n), n / 2) in
  List.rev
    (snd
       (List.fold_left
          (fun (stack, depths) op ->
            let next =
              match (op, stack) with
              | Go n, top :: _ when top = shown n -> stack
              | Go n, _ -> shown n :: stack
              | Swap n, _ :: rest -> shown n :: rest
              | Swap _, [] -> []
              | Back, _ :: rest -> rest
              | Back, [] -> []
            in
            (next, List.length next :: depths))
          ([], []) ops))

let gen_ops = Gen.(list_size (int_range 0 30) (oneof_weighted [ (4, map (fun n -> Go n) (int_range 0 11)); (2, map (fun n -> Swap n) (int_range 0 11)); (3, return Back) ]))
let print_ops ops = String.concat " " (List.map (function Go n -> Printf.sprintf "go%d" n | Swap n -> Printf.sprintf "swap%d" n | Back -> "esc") ops)

let words = Gen.(map (String.concat "\n") (list_size (int_range 0 18) (oneof_list [ "let x = 1"; "in"; "x"; ""; "(* a *)"; "y" ])))

let lines text = if text = "" then [] else String.split_on_char '\n' (if String.ends_with ~suffix:"\n" text then String.sub text 0 (String.length text - 1) else text)

let applied before hunks =
  let text line = match String.split_on_char ',' line with _ :: _ :: rest -> String.concat "," rest | _ -> failwith line in
  let rec go old at hunks =
    match hunks with
    | [] -> List.filteri (fun index _ -> index >= at) old
    | (start, count, kept) :: rest ->
        let from = max 0 (start - 1) in
        List.filteri (fun index _ -> index >= at && index < from) old @ kept @ go old (from + count) rest
  in
  go (lines before) 0
    (List.map
       (fun (start, count, body) -> (start, count, List.filter_map (fun line -> if line.[0] = '-' then None else Some (text line)) body))
       hunks)

let hunked before after =
  match call "hunked" (Value.V_tuple [ V_string before; V_string after ]) with
  | `List [ `List [ `Int added; `Int removed ]; `List hunks ] ->
      ( (added, removed),
        List.map
          (function
            | `List [ `List [ `Int old; `Int old_count; `Int fresh ]; `List [ `Int fresh_count; `List body ] ] ->
                ((old, old_count, fresh, fresh_count), List.map (function `String line -> line | other -> failwith (Yojson.Safe.to_string other)) body)
            | other -> failwith (Yojson.Safe.to_string other))
          hunks )
  | other -> failwith (Yojson.Safe.to_string other)

let () =
  Pbt.run
    [
      Test.make ~name:"the trail grows by one for each new view, stays for the view shown or a File | Diff flip, and Esc takes one step back" ~count:(Pbt.count 300) ~print:print_ops gen_ops
        (fun ops -> ints (call "opened" (ops_value ops)) = modelled ops);
      Test.make ~name:"from any view, Esc reaches the chat in exactly as many presses as the trail is deep" ~count:(Pbt.count 300) ~print:print_ops gen_ops (fun ops ->
          int (call "escapes" (ops_value ops)) = Option.value ~default:0 (List.nth_opt (List.rev (modelled ops)) 0));
      Test.make ~name:"j and k stay on a hunk, and one step down then up returns where it was unless at the last hunk" ~count:(Pbt.count 300)
        ~print:(fun (count, from, moves) -> Printf.sprintf "%d hunks from %d: %s" count from (String.concat "," (List.map string_of_int moves)))
        Gen.(triple (int_range 1 9) (int_range 0 8) (list_size (int_range 0 12) (oneof_list [ 1; -1 ])))
        (fun (count, from, moves) ->
          let from = min from (count - 1) in
          let seen = ints (call "stepped" (Value.V_tuple [ V_number (float_of_int count); V_number (float_of_int from); V_list (List.map (fun m -> Value.V_number (float_of_int m)) moves) ])) in
          List.for_all (fun at -> at >= 0 && at < count) seen
          && (from = count - 1 || ints (call "stepped" (Value.V_tuple [ V_number (float_of_int count); V_number (float_of_int from); V_list [ V_number 1.; V_number (-1.) ] ])) = [ from + 1; from ]));
      Test.make ~name:"a file's hunks number their lines in order, each holds a change, they count what the diff adds and removes, and they turn the old text into the new" ~count:(Pbt.count 300)
        ~print:(fun (before, after) -> Printf.sprintf "%S -> %S" before after)
        Gen.(pair words words)
        (fun (before, after) ->
          let (added, removed), hunks = hunked before after in
          let numbered prefix pick body = List.filter_map (fun line -> if List.mem line.[0] prefix then pick (String.split_on_char ',' (String.sub line 1 (String.length line - 1))) else None) body in
          let olds body = numbered [ '='; '-' ] (function a :: _ -> int_of_string_opt a | [] -> None) body in
          let news body = numbered [ '='; '+' ] (function _ :: b :: _ -> int_of_string_opt b | _ -> None) body in
          let consecutive start = List.for_all2 (fun index n -> n = start + index) in
          List.for_all
            (fun ((old, old_count, fresh, fresh_count), body) ->
              let o = olds body and n = news body in
              List.length o = old_count
              && List.length n = fresh_count
              && (o = [] || consecutive old (List.init old_count Fun.id) o)
              && (n = [] || consecutive fresh (List.init fresh_count Fun.id) n)
              && List.exists (fun line -> line.[0] <> '=') body)
            hunks
          && List.length (List.concat_map (fun (_, body) -> List.filter (fun line -> line.[0] = '+') body) hunks) = added
          && List.length (List.concat_map (fun (_, body) -> List.filter (fun line -> line.[0] = '-') body) hunks) = removed
          && applied before (List.map (fun ((old, old_count, _, _), body) -> (old, old_count, body)) hunks) = lines after);      Test.make ~name:"a file that is new, gone, grown in one place or written anew is compared in a turn's work, whatever its length" ~count:(Pbt.count 12)
        ~print:(fun (kept, size) -> Printf.sprintf "%d lines kept around %d" kept size)
        Gen.(pair (int_range 0 20) (int_range 1000 3000))
        (fun (kept, size) ->
          let numbered name count = List.init count (fun at -> Printf.sprintf "%s %d" name at) in
          let around body = String.concat "\n" (numbered "head" kept @ body @ numbered "tail" kept) in
          let short = around [] and long = around (numbered "line" size) in
          let anew = around (numbered "other" size) in
          fst (hunked short long) = (size, 0) && fst (hunked long short) = (0, size) && fst (hunked long anew) = (size, size));
      Test.make ~name:"a file's diff keeps as many lines as the longest common part of the two texts" ~count:(Pbt.count 300)
        ~print:(fun (before, after) -> Printf.sprintf "%S -> %S" before after)
        Gen.(pair words words)
        (fun (before, after) ->
          let common =
            List.fold_left
              (fun above line ->
                let _, _, row =
                  List.fold_left2
                    (fun (corner, left, row) over other ->
                      let here = if String.equal line other then corner + 1 else max left over in
                      (over, here, here :: row))
                    (0, 0, []) above (lines after)
                in
                List.rev row)
              (List.map (fun _ -> 0) (lines after))
              (lines before)
          in
          let kept = List.fold_left max 0 common in
          fst (hunked before after) = (List.length (lines after) - kept, List.length (lines before) - kept));
    ]
