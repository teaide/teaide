(* The thread's folded action lines (shell/src/Steps.elm), interpreted by teagent: the same Elm the shell compiles folds
   two or more action lines in a row into one summary line, keeps every turn in order, and lets words split the runs. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (run)";
      "";
      "import Steps exposing (Kind(..), Piece(..), fold)";
      "";
      "";
      "run : List ( Int, List String ) -> List ( String, List Int )";
      "run items =";
      "    let";
      "        kind name =";
      "            case name of";
      "                \"ReadFile\" -> ReadFile";
      "                \"Searched\" -> Searched";
      "                \"Looked\" -> Looked";
      "                \"Listed\" -> Listed";
      "                \"Cloned\" -> Cloned";
      "                \"Ran\" -> Ran";
      "                \"Edited\" -> Edited";
      "                \"Opened\" -> Opened";
      "                \"MadeWorktree\" -> MadeWorktree";
      "                \"Used\" -> Used";
      "                \"Failed\" -> Failed";
      "                \"WebSearched\" -> WebSearched";
      "                _ -> WebRead";
      "";
      "        lines ( _, names ) =";
      "            case names of";
      "                \"words\" :: _ -> Nothing";
      "                _ -> Just (List.map kind names)";
      "";
      "        drawn piece =";
      "            case piece of";
      "                Alone ( at, _ ) -> ( \"\", [ at ] )";
      "                Folded folded -> ( folded.summary, List.map Tuple.first (folded.first :: folded.rest) )";
      "    in";
      "    List.map drawn (fold lines items)";
      "";
    ]

let program, run =
  let entry = { Value.module_name = "Harness"; name = "run" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Steps", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match Interp.lookup program entry with Ok (V_closure closure) -> (program, closure) | _ -> failwith "Harness.run is not a function")

(** A turn of the thread: the model's or the person's words, or an action turn with its lines (an edit has one per file, maybe none). *)
type turn = Words | Lines of string list

let folded turns =
  let items = List.mapi (fun at turn -> Value.V_tuple [ V_number (float_of_int at); V_list (List.map (fun name -> Value.V_string name) (match turn with Words -> [ "words" ] | Lines names -> names)) ]) turns in
  match Result.map Wire.json (Interp.apply program run (V_list items)) with
  | Ok (`List pieces) ->
      List.map
        (function
          | `List [ `String summary; `List ats ] -> (summary, List.map (function `Int at -> at | other -> failwith (Yojson.Safe.to_string other)) ats)
          | other -> failwith ("Harness.run answered " ^ Yojson.Safe.to_string other))
        pieces
  | Ok other -> failwith ("Harness.run answered " ^ Yojson.Safe.to_string other)
  | Error _ -> failwith "Harness.run stopped"

let expected turns =
  let summary names =
    let phrase = function
      | "ReadFile" -> ("read", "file", "files")
      | "Searched" -> ("searched", "time", "times")
      | "Looked" -> ("looked for", "project", "projects")
      | "Listed" -> ("listed", "folder", "folders")
      | "Cloned" -> ("cloned", "repository", "repositories")
      | "Ran" -> ("ran", "command", "commands")
      | "Edited" -> ("edited", "file", "files")
      | "Opened" -> ("opened", "project", "projects")
      | "MadeWorktree" -> ("made", "worktree", "worktrees")
      | "Used" -> ("used", "tool", "tools")
      | "Failed" -> ("failed", "program", "programs")
      | "WebSearched" -> ("searched the web", "time", "times")
      | _ -> ("read", "page", "pages")
    in
    let counted =
      List.fold_left (fun tally name -> if List.mem_assoc name tally then List.map (fun (seen, count) -> (seen, if seen = name then count + 1 else count)) tally else tally @ [ (name, 1) ]) [] names
    in
    String.capitalize_ascii
      (String.concat ", "
         (List.map
            (fun (name, count) ->
              let said, one, many = phrase name in
              Printf.sprintf "%s %d %s" said count (if count = 1 then one else many))
            counted))
  in
  let flush run pieces =
    match List.rev run with
    | [] -> pieces
    | ordered ->
        let names = List.concat_map snd ordered in
        if List.length names > 1 then (summary names, List.map fst ordered) :: pieces else List.rev_append (List.map (fun (at, _) -> ("", [ at ])) ordered) pieces
  in
  let run, pieces =
    List.fold_left
      (fun (run, pieces) (at, turn) -> match turn with Words -> ([], ("", [ at ]) :: flush run pieces) | Lines names -> ((at, names) :: run, pieces))
      ([], [])
      (List.mapi (fun at turn -> (at, turn)) turns)
  in
  List.rev (flush run pieces)

let checked name check =
  let thread =
    let kinds = [ "ReadFile"; "Searched"; "Looked"; "Listed"; "Cloned"; "Ran"; "Edited"; "Opened"; "MadeWorktree"; "Used"; "Failed"; "WebSearched"; "WebRead" ] in
    Gen.(
      list_size (int_range 0 14)
        (oneof_weighted
           [
             (2, return Words);
             (5, map (fun kind -> Lines [ kind ]) (oneof_list kinds));
             (1, map (fun count -> Lines (List.init count (fun _ -> "Edited"))) (int_range 0 3));
           ]))
  in
  Test.make ~name ~count:(Pbt.count 300)
    ~print:(fun turns -> String.concat " · " (List.map (function Words -> "words" | Lines names -> "[" ^ String.concat "," names ^ "]") turns))
    thread check

let () =
  Pbt.run
    [
      checked "folding keeps every turn of the thread, once and in order" (fun turns -> List.concat_map snd (folded turns) = List.init (List.length turns) Fun.id);
      checked "two or more action lines in a row fold into one piece, words split the runs, a single line stays plain, and the summary counts each kind in order of first appearance" (fun turns ->
          folded turns = expected turns);
      checked "a fold holds only action turns, two or more lines of them, and its summary starts with a capital and counts every line" (fun turns ->
          let lines at = match List.nth turns at with Words -> None | Lines names -> Some names in
          List.for_all
            (fun (summary, ats) ->
              summary = ""
              ||
              let held = List.filter_map lines ats in
              let total = List.length (List.concat held) in
              List.length held = List.length ats
              && total >= 2
              && Char.uppercase_ascii summary.[0] = summary.[0]
              && List.fold_left ( + ) 0 (List.filter_map (fun part -> List.find_map int_of_string_opt (String.split_on_char ' ' part)) (String.split_on_char ',' summary)) = total)
            (folded turns));
    ]
