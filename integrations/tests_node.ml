open Jsonkit.Primitives

(** What a package.json says of the packages it needs. *)
type package = {
  dependencies : Derived.Keys.t option; [@option]
  dev_dependencies : Derived.Keys.t option; [@key "devDependencies"] [@option]
}
[@@deriving of_json]

(** A report of Jest, or of Vitest in Jest's form. *)
module Jest_report = struct
  type status = Passed [@name "passed"] | Failed [@name "failed"] | Other of Jsonkit.unknown_variant_case [@catch_all]
  [@@deriving of_json] [@@compact_variants]

  type location = { line : int option [@option] } [@@deriving of_json]

  type assertion = {
    ancestor_titles : string Derived.Sifted.t; [@key "ancestorTitles"] [@default Derived.Sifted.Sifted []]
    title : string option; [@option]
    location : location option; [@option]
    failure_messages : string Derived.Sifted.t; [@key "failureMessages"] [@default Derived.Sifted.Sifted []]
    status : status option; [@option]
    duration : float option; [@option]
  }
  [@@deriving of_json]

  (** One file's tests. *)
  type file = {
    name : string option; [@option]
    assertion_results : assertion Derived.Sifted.t; [@key "assertionResults"] [@default Derived.Sifted.Sifted []]
    message : string option; [@option]
  }
  [@@deriving of_json]

  type t = { test_results : file Derived.Sifted.t [@key "testResults"] [@default Derived.Sifted.Sifted []] } [@@deriving of_json]
end

(** A report of Playwright's JSON reporter. *)
module Playwright_report = struct
  type status = Unexpected [@name "unexpected"] | Skipped [@name "skipped"] | Other of Jsonkit.unknown_variant_case [@catch_all]
  [@@deriving of_json] [@@compact_variants]

  type error = { message : string option [@option] } [@@deriving of_json]
  type result = { error : error option; [@option] duration : int option [@option] } [@@deriving of_json]

  (** One run of a spec, in one project. *)
  type run = { status : status option; [@option] results : result Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

  type spec = {
    file : string option; [@option]
    tests : run Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
    title : string option; [@option]
    line : int option; [@option]
  }
  [@@deriving of_json]

  type suite = {
    title : string option; [@option]
    specs : spec Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
    suites : suite Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
  }
  [@@deriving of_json]

  type config = { root_dir : string option [@key "rootDir"] [@option] } [@@deriving of_json]
  type t = { config : config option; [@option] suites : suite Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]
end

(** A word of JavaScript after which a value stands, so that a slash there opens a regular expression. *)
type before_value =
  | Return [@name "return"]
  | Typeof [@name "typeof"]
  | Case [@name "case"]
  | In [@name "in"]
  | Of [@name "of"]
  | Do [@name "do"]
  | Else [@name "else"]
  | Void [@name "void"]
  | Delete [@name "delete"]
  | Throw [@name "throw"]
  | New [@name "new"]
  | Instanceof [@name "instanceof"]
  | Yield [@name "yield"]
  | Await [@name "await"]
[@@deriving of_json] [@@compact_variants]

let scan text =
  let n = String.length text in
  let at i = if i < n then text.[i] else '\000' in
  let line = ref 1 and depth = ref 0 and stack = ref [] and previous = ref '(' and found = ref [] in
  let rec past_string quote i =
    if i >= n then n
    else
      match text.[i] with
      | '\\' ->
          if at (i + 1) = '\n' then incr line;
          past_string quote (i + 2)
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
          previous := Option.fold ~none:'a' ~some:(fun (_ : before_value) -> '(') (Derived.Word.read before_value_of_json (String.sub text i (last - i)));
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
                match Derived.parsed package_of_json text with
                | Error (`Derived _) -> None
                | Ok { dependencies; dev_dependencies } ->
                    let names = Option.fold ~none:[] ~some:(fun (Derived.Keys.Keys names) -> names) in
                    let declared = names dependencies @ names dev_dependencies in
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
  let report = Tests_project.read project (Filename.concat reports "report.json") in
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
  let jestlike ({ test_results = Sifted results } : Jest_report.t) =
    List.concat_map
      (fun ({ name; assertion_results = Sifted assertions; message } : Jest_report.file) ->
        let file = Tests_project.of_absolute project (Option.value ~default:"" name) in
        match (assertions, message) with
        | [], Some message when String.trim message <> "" ->
            [ { Tests_case.case = { file = Some file; group = []; title = Filename.basename file; line = None }; verdict = Failed { message = Tests_text.message message; comparison = None }; ms = None } ]
        | _ ->
            List.map
              (fun ({ ancestor_titles = Sifted group; title; location; failure_messages = Sifted messages; status; duration } : Jest_report.assertion) ->
                let title = Option.value ~default:"" title in
                let case =
                  {
                    Tests_case.file = Some file;
                    group;
                    title;
                    line = Option.fold ~none:(located file group title) ~some:Option.some (Option.bind location (fun (location : Jest_report.location) -> location.line));
                  }
                in
                let raw = String.concat "\n" messages in
                {
                  Tests_case.case;
                  verdict =
                    (match status with
                    | Some Passed -> Passed
                    | Some Failed ->
                        Failed
                          {
                            message = Tests_text.message raw;
                            comparison =
                              Option.fold ~none:(Tests_text.compared raw) ~some:Option.some
                                (List.assoc_opt (String.concat " > " (Tests_project.relative ~dir:suite.dir file :: group @ [ title ])) tapped);
                          }
                    | Some (Other _) | None -> Skipped);
                  ms = Option.map (fun ms -> int_of_float (Float.round ms)) duration;
                })
              assertions)
      results
  in
  let playwright ({ config; suites = Sifted suites } : Playwright_report.t) =
    let root =
      Option.value ~default:(Tests_project.absolute project suite.dir) (Option.bind config (fun (config : Playwright_report.config) -> config.root_dir))
    in
    let rec walk group depth ({ title; specs = Sifted specs; suites = Sifted inner_suites } : Playwright_report.suite) =
      let inner = if depth = 0 then group else group @ [ Option.value ~default:"" title ] in
      List.map
        (fun ({ file; tests = Sifted runs; title; line } : Playwright_report.spec) ->
          let file = Tests_project.of_absolute project (Filename.concat root (Option.value ~default:"" file)) in
          let statuses = List.filter_map (fun (run : Playwright_report.run) -> run.status) runs in
          let results = List.concat_map (fun ({ results = Sifted results; _ } : Playwright_report.run) -> results) runs in
          let errors =
            List.filter_map (fun (result : Playwright_report.result) -> Option.bind result.error (fun (error : Playwright_report.error) -> error.message)) results
          in
          {
            Tests_case.case = { file = Some file; group = inner; title = Option.value ~default:"" title; line };
            verdict =
              (match
                 ( List.exists (function Playwright_report.Unexpected -> true | Skipped | Other _ -> false) statuses,
                   List.for_all (function Playwright_report.Skipped -> true | Unexpected | Other _ -> false) statuses )
               with
              | true, _ ->
                  let raw = Option.value ~default:"" (List.nth_opt errors 0) in
                  Failed { message = Tests_text.message raw; comparison = Tests_text.compared raw }
              | false, true -> Skipped
              | false, false -> Passed);
            ms = Some (List.fold_left (fun total (result : Playwright_report.result) -> total + Option.value ~default:0 result.duration) 0 results);
          })
        specs
      @ List.concat_map (walk inner (depth + 1)) inner_suites
    in
    List.concat_map (walk [] 0) suites
  in
  ( Option.fold ~none:[]
      ~some:(fun text ->
        match suite.runner with
        | Playwright -> Result.fold ~ok:playwright ~error:(fun (`Derived _) -> []) (Derived.parsed Playwright_report.of_json text)
        | Vitest | Jest | Dune_test _ | Dune_inline _ | Pytest | Gradle | Maven -> Result.fold ~ok:jestlike ~error:(fun (`Derived _) -> []) (Derived.parsed Jest_report.of_json text))
      report,
    streamed )
