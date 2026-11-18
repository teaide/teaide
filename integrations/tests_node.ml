let scan text =
  let n = String.length text in
  let at i = if i < n then text.[i] else '\000' in
  let line = ref 1 and depth = ref 0 and stack = ref [] and previous = ref '(' and found = ref [] in
  let rec past_string quote i =
    if i >= n then n
    else
      match text.[i] with
      | '\\' -> past_string quote (i + 2)
      | '\n' when quote <> '`' -> i
      | '\n' ->
          incr line;
          past_string quote (i + 1)
      | '$' when quote = '`' && at (i + 1) = '{' ->
          let rec inner j braces =
            if j >= n then n
            else
              match text.[j] with
              | '{' -> inner (j + 1) (braces + 1)
              | '}' when braces = 1 -> j + 1
              | '}' -> inner (j + 1) (braces - 1)
              | '\n' ->
                  incr line;
                  inner (j + 1) braces
              | '"' | '\'' | '`' -> inner (past_string text.[j] (j + 1)) braces
              | _ -> inner (j + 1) braces
          in
          past_string quote (inner (i + 1) 0)
      | c when c = quote -> i + 1
      | _ -> past_string quote (i + 1)
  in
  let literal i =
    match at i with
    | ('"' | '\'' | '`') as quote ->
        let rec read j acc =
          if j >= n then None
          else
            match text.[j] with
            | '\\' when j + 1 < n -> read (j + 2) (text.[j + 1] :: acc)
            | '$' when quote = '`' && at (j + 1) = '{' -> None
            | '\n' when quote <> '`' -> None
            | c when c = quote -> Some (String.of_seq (List.to_seq (List.rev acc)))
            | c -> read (j + 1) (c :: acc)
        in
        read (i + 1) []
    | _ -> None
  in
  let identifier c = match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '$' -> true | _ -> false in
  let rec skip_blank i = if i < n && String.contains " \t\r\n" text.[i] then skip_blank (i + 1) else i in
  let groups = [ "describe"; "context"; "suite" ] and tests = [ "it"; "test"; "specify" ] in
  let modifiers =
    [ "only"; "skip"; "todo"; "fails"; "fail"; "failing"; "concurrent"; "sequential"; "serial"; "parallel"; "fixme"; "slow"; "describe" ]
  in
  let rec walk i =
    if i < n then
      match text.[i] with
      | '\n' ->
          incr line;
          walk (i + 1)
      | ' ' | '\t' | '\r' -> walk (i + 1)
      | '/' when at (i + 1) = '/' -> walk (Option.value ~default:n (String.index_from_opt text i '\n'))
      | '/' when at (i + 1) = '*' ->
          let rec close j =
            if j + 1 >= n then n
            else if text.[j] = '*' && text.[j + 1] = '/' then j + 2
            else (
              if text.[j] = '\n' then incr line;
              close (j + 1))
          in
          walk (close (i + 2))
      | ('"' | '\'' | '`') as quote ->
          previous := '"';
          walk (past_string quote (i + 1))
      | '/' when String.contains "(,=:[!&|?{};+-*%<>~^" !previous ->
          let rec close j classed =
            if j >= n || text.[j] = '\n' then j
            else
              match (text.[j], classed) with
              | '\\', _ -> close (j + 2) classed
              | '[', `Plain -> close (j + 1) `Classed
              | ']', `Classed -> close (j + 1) `Plain
              | '/', `Plain -> j + 1
              | _ -> close (j + 1) classed
          in
          previous := 'a';
          walk (close (i + 1) `Plain)
      | '{' ->
          incr depth;
          previous := '{';
          walk (i + 1)
      | '}' ->
          decr depth;
          stack := List.filter (fun (_, opened) -> opened < !depth) !stack;
          previous := '}';
          walk (i + 1)
      | c when identifier c ->
          let rec ending j = if j < n && (identifier text.[j] || (text.[j] = '.' && j + 1 < n && identifier text.[j + 1])) then ending (j + 1) else j in
          let last = ending i in
          let chain = String.split_on_char '.' (String.sub text i (last - i)) in
          let open_paren = skip_blank last in
          (match (!previous, chain, at open_paren) with
          | '.', _, _ -> ()
          | _, head :: members, '(' when List.for_all (fun member -> List.mem member modifiers) members ->
              let grouping = List.mem head groups || (head = "test" && List.mem "describe" members) in
              Option.iter
                (fun title ->
                  match (grouping, List.mem head tests) with
                  | true, _ -> stack := (title, !depth) :: !stack
                  | false, true -> found := (List.rev_map fst !stack, title, !line) :: !found
                  | false, false -> ())
                (literal (skip_blank (open_paren + 1)))
          | _ -> ());
          previous := 'a';
          walk last
      | c ->
          previous := c;
          walk (i + 1)
  in
  walk 0;
  List.rev !found

let discover (project : Tests_project.t) =
  let packages =
    List.filter_map
      (fun (dir, files) ->
        match List.mem "package.json" files with
        | false -> None
        | true ->
            Option.bind (Tests_project.read project (Tests_case.joined dir "package.json")) (fun text ->
                match Yojson.Safe.from_string text with
                | exception Yojson.Json_error _ -> None
                | json ->
                    let names key = match Yojson.Safe.Util.member key json with `Assoc fields -> List.map fst fields | _ -> [] in
                    let declared = names "dependencies" @ names "devDependencies" in
                    let runners =
                      List.filter_map
                        (fun (package, runner) -> if List.mem package declared then Some runner else None)
                        [ ("vitest", Tests_case.Vitest); ("jest", Tests_case.Jest); ("@playwright/test", Tests_case.Playwright) ]
                    in
                    match runners with [] -> None | _ -> Some (dir, runners)))
      project.dirs
  in
  let owner dir = List.fold_left (fun best (root, _) -> if Tests_project.under root dir && String.length root >= String.length best then root else best) "" packages in
  List.concat_map
    (fun (dir, runners) ->
      let testing name = Str.string_match (Str.regexp ".*\\.\\(test\\|spec\\)\\.[cm]?[jt]sx?$") name 0 in
      let files =
        List.concat_map
          (fun (sub, names) ->
            match Tests_project.under dir sub && owner sub = dir with
            | false -> []
            | true ->
                List.filter_map
                  (fun name ->
                    let jested = List.mem "__tests__" (String.split_on_char '/' sub) && Str.string_match (Str.regexp ".*\\.[cm]?[jt]sx?$") name 0 in
                    if testing name || jested then Some (Tests_case.joined sub name) else None)
                  names)
          project.dirs
      in
      let config =
        List.find_map
          (fun name -> Tests_project.read project (Tests_case.joined dir name))
          [ "playwright.config.ts"; "playwright.config.js"; "playwright.config.mjs"; "playwright.config.mts" ]
      in
      let browsing =
        Option.bind config (fun text ->
            match Str.search_forward (Str.regexp "testDir *: *['\"`]\\([^'\"`]*\\)['\"`]") text 0 with
            | exception Not_found -> None
            | _ ->
                let folder = Str.matched_group 1 text in
                let folder = Option.value ~default:folder (Tests_text.after ~prefix:"./" folder) in
                match folder with "" | "." -> None | _ -> Some (Tests_case.joined dir folder))
      in
      let sharing = match (List.mem Tests_case.Playwright runners, runners) with true, _ :: _ :: _ -> `Shared | _ -> `Alone in
      let mine (runner : Tests_case.runner) file =
        match (runner, sharing, browsing) with
        | _, `Alone, _ -> true
        | Playwright, `Shared, Some folder -> Tests_project.under folder file
        | Playwright, `Shared, None -> Str.string_match (Str.regexp ".*\\.spec\\.") (Filename.basename file) 0
        | _, `Shared, Some folder -> not (Tests_project.under folder file)
        | _, `Shared, None -> not (Str.string_match (Str.regexp ".*\\.spec\\.") (Filename.basename file) 0)
      in
      List.map
        (fun runner ->
          {
            Tests_case.runner;
            dir;
            cases =
              List.concat_map
                (fun file ->
                  Option.fold ~none:[]
                    ~some:(fun text -> List.map (fun (group, title, line) -> { Tests_case.file = Some file; group; title; line = Some line }) (scan text))
                    (Tests_project.read project file))
                (List.filter (mine runner) files);
          })
        runners)
    packages

let command (project : Tests_project.t) (suite : Tests_case.suite) (pick : Tests_case.pick) ~reports (watch : Tests_case.watch) (coverage : Tests_case.coverage) =
  let picked = match pick with Everything -> [] | Cases (case, more) -> case :: more in
  let files =
    List.sort_uniq compare (List.filter_map (fun (case : Tests_case.case) -> Option.map (Tests_project.relative ~dir:suite.dir) case.file) picked)
  in
  let names =
    let separators = match suite.runner with Vitest -> [ " > "; " " ] | Jest | Playwright | Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven -> [ " " ] in
    String.concat "|"
      (List.concat_map
         (fun (case : Tests_case.case) ->
           List.map
             (fun separator -> Str.global_replace (Str.regexp "[][\\\\^$.|?*+(){}]") "\\\\\\0" (String.concat separator (case.group @ [ case.title ])))
             separators)
         picked)
  in
  let pattern = match picked with [] -> [] | _ -> [ "-t"; "^(" ^ names ^ ")$" ] in
  let provider =
    Option.bind (Tests_project.read project (Tests_case.joined suite.dir "package.json")) (fun text ->
        List.find_opt
          (fun package -> Str.string_match (Str.regexp (".*\"" ^ Str.quote package ^ "\"")) (String.concat " " (String.split_on_char '\n' text)) 0)
          [ "@vitest/coverage-v8"; "@vitest/coverage-istanbul" ])
  in
  let report = Filename.concat reports "report.json" and covered = Filename.concat reports "coverage" in
  let line words = Printf.sprintf "cd %s && NO_COLOR=1 FORCE_COLOR=0 %s" (Filename.quote suite.dir) (String.concat " " words) in
  match (suite.runner, watch) with
  | Vitest, _ ->
      Ok
        (line
           ([ "npx"; "--no"; "--"; "vitest"; (match watch with Once -> "run" | Watching -> "--watch"); "--includeTaskLocation"; "--reporter=tap-flat"; "--reporter=json" ]
           @ List.map Filename.quote [ "--outputFile.json=" ^ report ]
           @ (match (coverage, provider) with
             | Covered, Some _ ->
                 [ "--coverage.enabled"; "--coverage.reportOnFailure"; "--coverage.reporter=json-summary" ] @ List.map Filename.quote [ "--coverage.reportsDirectory=" ^ covered ]
             | Covered, None | Uncovered, _ -> [])
           @ List.map Filename.quote files @ List.map Filename.quote pattern))
  | Jest, Once ->
      Ok
        (line
           ([ "npx"; "--no"; "--"; "jest"; "--ci"; "--verbose"; "--json"; "--testLocationInResults" ]
           @ List.map Filename.quote [ "--outputFile=" ^ report ]
           @ (match coverage with Covered -> [ "--coverage"; "--coverageReporters=json-summary" ] @ List.map Filename.quote [ "--coverageDirectory=" ^ covered ] | Uncovered -> [])
           @ (match files with [] -> [] | _ -> "--runTestsByPath" :: List.map Filename.quote files)
           @ List.map Filename.quote pattern))
  | Playwright, Once ->
      let located =
        List.filter_map
          (fun (case : Tests_case.case) ->
            Option.bind case.file (fun file -> Option.map (fun at -> Printf.sprintf "%s:%d" (Tests_project.relative ~dir:suite.dir file) at) case.line))
          picked
      in
      Ok
        (Printf.sprintf "cd %s && NO_COLOR=1 FORCE_COLOR=0 PLAYWRIGHT_JSON_OUTPUT_NAME=%s npx --no -- playwright test --reporter=list,json %s"
           (Filename.quote suite.dir) (Filename.quote report)
           (String.concat " " (List.map Filename.quote (if List.length located = List.length picked then located else files @ (match picked with [] -> [] | _ -> [ "-g"; names ])))))
  | (Jest | Playwright), Watching | (Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven), _ -> Error `Watch_unsupported

let read (project : Tests_project.t) (suite : Tests_case.suite) ~reports ~output =
  let report = Option.bind (Tests_project.read project (Filename.concat reports "report.json")) (fun text -> match Yojson.Safe.from_string text with exception Yojson.Json_error _ -> None | json -> Some json) in
  let counted pattern = List.length (List.filter (fun line -> Str.string_match (Str.regexp pattern) line 0) output) in
  let streamed =
    match suite.runner with
    | Vitest -> counted "\\(not \\)?ok [0-9]+ - "
    | Jest -> counted " +\\(✓\\|✕\\|○\\|√\\|×\\) "
    | Playwright -> counted " +\\(✓\\|✘\\|-\\|ok\\|x\\) +[0-9]+ "
    | Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven -> 0
  in
  let located file group title =
    List.find_map
      (fun (case : Tests_case.case) -> if case.file = Some file && case.group = group && case.title = title then case.line else None)
      suite.cases
  in
  let open Yojson.Safe.Util in
  let tapped =
    let rec blocks acc = function
      | [] -> acc
      | line :: rest -> (
          match
            Option.bind (Tests_text.after ~prefix:"not ok " line) (fun tail ->
                match Str.search_forward (Str.regexp_string " - ") tail 0 with
                | exception Not_found -> None
                | dash -> Some (String.sub tail (dash + 3) (String.length tail - dash - 3)))
          with
          | Some name ->
              let rec yaml acc = function
                | [] -> (List.rev acc, [])
                | next :: more when String.trim next = "..." -> (List.rev acc, more)
                | next :: more when Str.string_match (Str.regexp "\\(not \\)?ok [0-9]+ - ") next 0 -> (List.rev acc, next :: more)
                | next :: more -> yaml (next :: acc) more
              in
              let body, more = yaml [] rest in
              let text = String.concat "\n" body in
              let value key =
                Option.map
                  (fun start ->
                    let buffer = Buffer.create 64 in
                    let rec read i =
                      if i < String.length text then
                        match text.[i] with
                        | '\\' when i + 1 < String.length text ->
                            Buffer.add_char buffer (match text.[i + 1] with 'n' -> '\n' | 't' -> '\t' | c -> c);
                            read (i + 2)
                        | '"' -> ()
                        | c ->
                            Buffer.add_char buffer c;
                            read (i + 1)
                    in
                    read (start + String.length key);
                    Buffer.contents buffer)
                  (match Str.search_forward (Str.regexp_string key) text 0 with exception Not_found -> None | found -> Some found)
              in
              let found = Option.bind (value "expected: \"") (fun expected -> Option.map (fun actual -> { Tests_case.expected; actual }) (value "actual: \"")) in
              let name = match Str.search_backward (Str.regexp_string " # ") name (String.length name) with exception Not_found -> name | cut -> String.sub name 0 cut in
              blocks (Option.fold ~none:acc ~some:(fun compared -> (String.trim name, compared) :: acc) found) more
          | None -> blocks acc rest)
    in
    match suite.runner with Vitest -> blocks [] output | Jest | Playwright | Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven -> []
  in
  let jestlike json =
    List.concat_map
      (fun result ->
        let file = Tests_project.of_absolute project (Option.value ~default:"" (to_string_option (member "name" result))) in
        let assertions = Option.value ~default:[] (to_option to_list (member "assertionResults" result)) in
        match (assertions, to_string_option (member "message" result)) with
        | [], Some message when String.trim message <> "" ->
            [ { Tests_case.case = { file = Some file; group = []; title = Filename.basename file; line = None }; verdict = Failed { message = Tests_text.message message; comparison = None }; ms = None } ]
        | _ ->
            List.map
              (fun assertion ->
                let group = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "ancestorTitles" assertion))) in
                let title = Option.value ~default:"" (to_string_option (member "title" assertion)) in
                let case =
                  {
                    Tests_case.file = Some file;
                    group;
                    title;
                    line = Option.fold ~none:(located file group title) ~some:Option.some (to_int_option (member "line" (member "location" assertion)));
                  }
                in
                let raw = String.concat "\n" (List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "failureMessages" assertion)))) in
                {
                  Tests_case.case;
                  verdict =
                    (match to_string_option (member "status" assertion) with
                    | Some "passed" -> Passed
                    | Some "failed" ->
                        Failed
                          {
                            message = Tests_text.message raw;
                            comparison =
                              Option.fold ~none:(Tests_text.compared raw) ~some:Option.some
                                (List.assoc_opt (String.concat " > " (Tests_project.relative ~dir:suite.dir file :: group @ [ title ])) tapped);
                          }
                    | Some _ | None -> Skipped);
                  ms = Option.map (fun ms -> int_of_float (Float.round ms)) (to_number_option (member "duration" assertion));
                })
              assertions)
      (Option.value ~default:[] (to_option to_list (member "testResults" json)))
  in
  let playwright json =
    let root = Option.value ~default:(Tests_project.absolute project suite.dir) (to_string_option (member "rootDir" (member "config" json))) in
    let rec walk group depth suite_json =
      let title = Option.value ~default:"" (to_string_option (member "title" suite_json)) in
      let inner = if depth = 0 then group else group @ [ title ] in
      List.map
        (fun spec ->
          let file = Tests_project.of_absolute project (Filename.concat root (Option.value ~default:"" (to_string_option (member "file" spec)))) in
          let runs = Option.value ~default:[] (to_option to_list (member "tests" spec)) in
          let statuses = List.filter_map (fun run -> to_string_option (member "status" run)) runs in
          let results = List.concat_map (fun run -> Option.value ~default:[] (to_option to_list (member "results" run))) runs in
          let errors =
            List.filter_map
              (fun result -> Option.bind (to_option (member "message") (member "error" result)) to_string_option)
              results
          in
          {
            Tests_case.case = { file = Some file; group = inner; title = Option.value ~default:"" (to_string_option (member "title" spec)); line = to_int_option (member "line" spec) };
            verdict =
              (match (List.mem "unexpected" statuses, List.for_all (fun status -> status = "skipped") statuses) with
              | true, _ ->
                  let raw = Option.value ~default:"" (List.nth_opt errors 0) in
                  Failed { message = Tests_text.message raw; comparison = Tests_text.compared raw }
              | false, true -> Skipped
              | false, false -> Passed);
            ms = Some (List.fold_left (fun total result -> total + Option.value ~default:0 (to_int_option (member "duration" result))) 0 results);
          })
        (Option.value ~default:[] (to_option to_list (member "specs" suite_json)))
      @ List.concat_map (walk inner (depth + 1)) (Option.value ~default:[] (to_option to_list (member "suites" suite_json)))
    in
    List.concat_map (walk [] 0) (Option.value ~default:[] (to_option to_list (member "suites" json)))
  in
  ( Option.fold ~none:[]
      ~some:(fun json -> match suite.runner with Playwright -> playwright json | Vitest | Jest | Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven -> jestlike json)
      report,
    streamed )
