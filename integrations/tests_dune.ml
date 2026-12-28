let discover (project : Tests_project.t) =
  match List.mem "dune-project" (Tests_project.files project ".") with
  | false -> []
  | true ->
      let atoms key stanza = Option.fold ~none:[] ~some:Tests_text.Sexp.atoms (Tests_text.Sexp.field key stanza) in
      let parsed =
        List.map
          (fun (dir, files) ->
            ( dir,
              match List.mem "dune" files with
              | false -> []
              | true -> Option.fold ~none:[] ~some:Tests_text.Sexp.parse (Tests_project.read project (Tests_case.joined dir "dune")) ))
          project.dirs
      in
      let data_only = List.concat_map (fun (dir, stanzas) -> List.concat_map (fun stanza -> List.map (Tests_case.joined dir) (atoms "data_only_dirs" stanza)) stanzas) parsed in
      let inline dir =
        let declared file index line =
          List.find_map
            (fun keyword ->
              let size = String.length keyword in
              let rec find i =
                if i + size > String.length line then None
                else if String.sub line i size = keyword && (i + size = String.length line || String.contains " \t" line.[i + size]) then
                  Some (String.trim (String.sub line (i + size) (String.length line - i - size)))
                else find (i + 1)
              in
              Option.map
                (fun rest ->
                  {
                    Tests_case.file = Some (Tests_case.joined dir file);
                    group = [];
                    title =
                      Option.fold
                        ~none:(Printf.sprintf "%s:%d" file (index + 1))
                        ~some:(fun quoted -> Option.value ~default:quoted (Scanf.sscanf_opt rest "%S" Fun.id))
                        (Tests_text.after ~prefix:"\"" rest);
                    line = Some (index + 1);
                  })
                (find 0))
            [ "let%test"; "let%test_unit"; "let%expect_test" ]
        in
        List.concat_map
          (fun file ->
            match Filename.check_suffix file ".ml" with
            | false -> []
            | true ->
                Option.fold ~none:[]
                  ~some:(fun text -> List.concat (List.mapi (fun index line -> Option.to_list (declared file index line)) (String.split_on_char '\n' text)))
                  (Tests_project.read project (Tests_case.joined dir file)))
          (Tests_project.files project dir)
      in
      List.concat_map
        (fun (dir, stanzas) ->
          match List.exists (fun excluded -> Tests_project.under excluded dir) data_only with
          | true -> []
          | false ->
              List.concat_map
                (fun stanza ->
                  let fields = match stanza with Tests_text.Sexp.List (_ :: fields) -> fields | List [] | Atom _ -> [] in
                  let inside key = List.concat_map (atoms key) fields in
                  match stanza with
                  | List (Atom "test" :: _) -> List.map (fun name -> { Tests_case.runner = Dune_test name; dir; cases = [] }) (inside "name")
                  | List (Atom "tests" :: _) -> List.map (fun name -> { Tests_case.runner = Dune_test name; dir; cases = [] }) (inside "names")
                  | List (Atom "library" :: _) when List.exists (fun field -> Option.is_some (Tests_text.Sexp.field "inline_tests" field)) fields ->
                      List.map (fun name -> { Tests_case.runner = Dune_inline name; dir; cases = inline dir }) (inside "name")
                  | List _ | Atom _ -> [])
                stanzas)
        parsed

let command (suite : Tests_case.suite) (watch : Tests_case.watch) =
  let mode = match watch with Once -> "--force" | Watching -> "--watch" in
  match (suite.runner, watch) with
  | Dune_test name, _ -> Ok (Printf.sprintf "dune runtest --root . %s %s" (Filename.quote (Tests_case.joined suite.dir (name ^ ".exe"))) mode)
  | Dune_inline name, Once -> Ok (Printf.sprintf "dune build --root . %s %s" (Filename.quote ("@" ^ Tests_case.joined suite.dir ("runtest-" ^ name))) mode)
  | Dune_inline _, Watching | (Vitest | Jest | Playwright | Pytest | Gradle | Maven), _ -> Error `Watch_unsupported

let read (project : Tests_project.t) (suite : Tests_case.suite) ~output (ending : Tests_case.ending) =
  let failed message = Tests_case.Failed { message; comparison = Tests_text.compared message } in
  let broke = List.exists (fun (outcome : Tests_case.outcome) -> match outcome.verdict with Failed _ -> true | Passed | Skipped -> false) in
  match suite.runner with
  | Dune_test name ->
      let source = Tests_case.joined suite.dir (name ^ ".ml") in
      let text = Tests_project.read project source in
      let case group title =
        {
          Tests_case.file = Option.map (fun _ -> source) text;
          group;
          title;
          line =
            Option.bind text (fun text ->
                let needle = "\"" ^ title ^ "\"" in
                let size = String.length needle in
                let rec at i line =
                  if i + size > String.length text then None
                  else if String.sub text i size = needle then Some line
                  else at (i + 1) (if text.[i] = '\n' then line + 1 else line)
                in
                at 0 1);
        }
      in
      let alcotest text =
        match List.filter (fun column -> column <> "") (List.map String.trim (Str.split (Str.regexp "  +") text)) with
        | group :: index :: titled when Option.is_some (int_of_string_opt index) && titled <> [] ->
            let title = String.concat " " titled in
            Some (group, if String.ends_with ~suffix:"." title then String.sub title 0 (String.length title - 1) else title)
        | _ -> None
      in
      let parsed lines =
        let rec details = function
          | [] -> []
          | line :: rest -> (
              match Option.bind (Tests_text.after ~prefix:"│ [FAIL]" line) (fun header -> alcotest (Str.global_replace (Str.regexp_string "│") "" header)) with
              | None -> details rest
              | Some named ->
                  let rec body acc = function
                    | [] -> (List.rev acc, [])
                    | next :: more when String.starts_with ~prefix:"──" (String.trim next) -> (List.rev acc, more)
                    | next :: more when List.exists (fun prefix -> String.starts_with ~prefix next) [ "│"; "└"; "┌" ] -> body acc more
                    | next :: more -> body (next :: acc) more
                  in
                  let detail, more = body [] rest in
                  (named, Tests_text.stripped (String.concat "\n" detail)) :: details more)
        in
        let explained = details lines in
        let tap rest =
          Option.bind (String.index_opt rest '-') (fun dash ->
              Option.map (fun _ -> String.trim (String.sub rest (dash + 1) (String.length rest - dash - 1))) (int_of_string_opt (String.trim (String.sub rest 0 dash))))
        in
        let alcotested =
          List.filter_map
            (fun line ->
              Option.bind
                (List.find_map
                   (fun (prefix, status) -> Option.map (fun rest -> (rest, status)) (Tests_text.after ~prefix (String.trim line)))
                   [ ("[OK]", `Passed); ("[FAIL]", `Failed); ("[SKIP]", `Skipped) ])
                (fun (rest, status) ->
                  Option.map
                    (fun (group, title) ->
                      {
                        Tests_case.case = case [ group ] title;
                        verdict =
                          (match status with
                          | `Passed -> Passed
                          | `Skipped -> Skipped
                          | `Failed -> failed (Option.value ~default:"" (List.assoc_opt (group, title) explained)));
                        ms = None;
                      })
                    (alcotest rest)))
            lines
        in
        let protocol =
          List.filter_map
            (fun line ->
              match (Tests_text.after ~prefix:"ok " line, Tests_text.after ~prefix:"not ok " line, Tests_text.after ~prefix:"FAIL " line) with
              | Some rest, _, _ ->
                  let title = Option.value ~default:(String.trim rest) (tap rest) in
                  let skip = Str.regexp_case_fold ".*# *skip" in
                  Some
                    {
                      Tests_case.case = case [] (if Str.string_match skip title 0 then String.trim (List.hd (String.split_on_char '#' title)) else title);
                      verdict = (if Str.string_match skip title 0 then Skipped else Passed);
                      ms = None;
                    }
              | None, Some rest, _ -> Some { case = case [] (Option.value ~default:(String.trim rest) (tap rest)); verdict = failed ""; ms = None }
              | None, None, Some rest ->
                  let title, reason =
                    match Str.bounded_split (Str.regexp_string ": ") (String.trim rest) 2 with [ title; reason ] -> (title, reason) | _ -> (String.trim rest, "")
                  in
                  Some { case = case [] title; verdict = failed reason; ms = None }
              | None, None, None -> None)
            lines
        in
        match alcotested with [] -> protocol | _ -> alcotested
      in
      let numbered outcomes =
        let seen = Hashtbl.create 64 in
        List.map
          (fun (outcome : Tests_case.outcome) ->
            let key = Tests_case.name outcome.case in
            let count = 1 + Option.value ~default:0 (Hashtbl.find_opt seen key) in
            Hashtbl.replace seen key count;
            match count with 1 -> outcome | _ -> { outcome with case = { outcome.case with title = Printf.sprintf "%s (%d)" outcome.case.title count } })
          outcomes
      in
      let cycles =
        List.fold_left
          (fun cycles line ->
            match cycles with
            | current :: older when String.starts_with ~prefix:"********** NEW BUILD" line -> [] :: current :: older
            | current :: older -> (line :: current) :: older
            | [] -> [ [ line ] ])
          [ [] ] output
      in
      let latest = Option.value ~default:[] (List.find_map (fun cycle -> match numbered (parsed (List.rev cycle)) with [] -> None | found -> Some found) cycles) in
      let build = match List.exists (String.starts_with ~prefix:"Error:") output with true -> `Broken | false -> `Built in
      let outcomes =
        match (ending, latest, build) with
        | Going, _, _ | Ended _, [], `Broken -> latest
        | Ended 0, [], `Built -> [ { Tests_case.case = case [] name; verdict = Passed; ms = None } ]
        | Ended code, _, _ when code <> 0 && not (broke latest) ->
            latest
            @ [
                {
                  Tests_case.case = case [] name;
                  verdict =
                    Failed
                      {
                        message = String.concat "\n" (List.filteri (fun i _ -> i >= List.length output - 30) output @ [ Printf.sprintf "exit %d" code ]);
                        comparison = None;
                      };
                  ms = None;
                };
              ]
        | Ended _, _, _ -> latest
      in
      (outcomes, 0)
  | Dune_inline _ -> (
      let rec failures acc file = function
        | [] -> List.rev acc
        | line :: rest -> (
            match (Tests_text.after ~prefix:"--- " line, Tests_text.after ~prefix:"@@ -" line, file, Tests_text.after ~prefix:"File \"" line) with
            | Some header, _, _, _ ->
                failures acc (Some (List.fold_left (fun path prefix -> Option.value ~default:path (Tests_text.after ~prefix path)) header [ "a/"; "_build/default/" ])) rest
            | None, Some range, Some path, _ ->
                let start, removed, added =
                  let ranges = Str.regexp "\\([0-9]+\\)\\(,\\([0-9]+\\)\\)? [+][0-9]+\\(,\\([0-9]+\\)\\)?" in
                  match Str.string_match ranges range 0 with
                  | false -> (1, 0, 0)
                  | true ->
                      let count group = match Str.matched_group group range with exception Not_found -> 1 | digits -> int_of_string digits in
                      (count 1, count 3, count 5)
                in
                let rec hunk old changed body ~removed ~added = function
                  | next :: more when removed > 0 || added > 0 -> (
                      let marked () = Some (Option.value ~default:old changed) in
                      match if next = "" then ' ' else next.[0] with
                      | '-' -> hunk (old + 1) (marked ()) (next :: body) ~removed:(removed - 1) ~added more
                      | '+' -> hunk old (marked ()) (next :: body) ~removed ~added:(added - 1) more
                      | ' ' -> hunk (old + 1) changed (next :: body) ~removed:(removed - 1) ~added:(added - 1) more
                      | _ -> hunk old changed body ~removed ~added more)
                  | more -> (changed, List.rev body, more)
                in
                let changed, body, more = hunk start None [] ~removed ~added rest in
                let side mark =
                  let kept = List.filter_map (fun l -> if l = "" then Some "" else if l.[0] = mark || l.[0] = ' ' then Some (String.sub l 1 (String.length l - 1)) else None) body in
                  let rec trimmed = function "" :: rest -> trimmed rest | lines -> lines in
                  String.concat "\n" (List.rev (trimmed (List.rev (trimmed kept))))
                in
                let changes = List.filter (fun l -> l <> "" && l.[0] <> ' ') body in
                failures
                  ((path, Option.value ~default:start changed, Tests_case.Failed { message = String.concat "\n" changes; comparison = Some { expected = side '-'; actual = side '+' } }) :: acc)
                  file more
            | None, _, _, Some tail when Str.string_match (Str.regexp "\\([^\"]+\\)\", line \\([0-9]+\\), characters [0-9-]+: \\(.+\\)") tail 0 ->
                failures ((Str.matched_group 1 tail, int_of_string (Str.matched_group 2 tail), failed (Str.matched_group 3 tail)) :: acc) file rest
            | None, _, _, _ -> failures acc file rest)
      in
      let owned (path, line, verdict) =
        ( Option.value
            ~default:{ Tests_case.file = Some path; group = []; title = Printf.sprintf "%s:%d" (Filename.basename path) line; line = Some line }
            (List.fold_left
               (fun best (case : Tests_case.case) ->
                 match (case.file, case.line) with
                 | Some file, Some at when file = path && at <= line && Option.fold ~none:true ~some:(fun (best : Tests_case.case) -> Option.value ~default:0 best.line <= at) best -> Some case
                 | _ -> best)
               None suite.cases),
          verdict )
      in
      let found = List.map owned (failures [] None output) in
      match ending with
      | Going -> ([], 0)
      | Ended code when code <> 0 && found = [] -> ([], 0)
      | Ended _ ->
          ( List.map (fun case -> { Tests_case.case; verdict = Option.value ~default:Tests_case.Passed (List.assoc_opt case found); ms = None }) suite.cases
            @ List.filter_map (fun (case, verdict) -> if List.mem case suite.cases then None else Some { Tests_case.case; verdict; ms = None }) found,
            0 ))
  | Vitest | Jest | Playwright | Pytest | Gradle | Maven -> ([], 0)
