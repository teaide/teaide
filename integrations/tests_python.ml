(** What a block of a Python file holds for pytest: the tests of a class, or nothing it looks into. *)
type holds = Tests_of of string | Nothing

(** A block open where a line stands, by the indentation of the line that opened it. *)
type scope = { indent : int; holds : holds }

(** Whether a line starts as code or inside a string of three quotes. *)
type reading = Code | Quoted of string

let discover (project : Tests_project.t) =
  let continued reading line =
    let n = String.length line in
    let triple i = if i + 3 <= n && (line.[i] = '"' || line.[i] = '\'') && String.sub line i 3 = String.make 3 line.[i] then Some (String.sub line i 3) else None in
    let rec from reading i =
      if i >= n then reading
      else
        match (reading, line.[i], triple i) with
        | Quoted _, '\\', _ -> from reading (i + 2)
        | Quoted quote, _, Some closing when closing = quote -> from Code (i + 3)
        | Quoted _, _, _ -> from reading (i + 1)
        | Code, '#', _ -> Code
        | Code, _, Some quote -> from (Quoted quote) (i + 3)
        | Code, (('"' | '\'') as quote), None -> from Code (short quote (i + 1))
        | Code, _, None -> from Code (i + 1)
    and short quote i = if i >= n then n else if line.[i] = '\\' then short quote (i + 2) else if line.[i] = quote then i + 1 else short quote (i + 1) in
    from reading 0
  in
  let testing name = Str.string_match (Str.regexp "\\(test_.*\\|.*_test\\)\\.py$") name 0 in
  let configured =
    List.filter_map
      (fun (dir, files) ->
        let says file marker =
          List.mem file files
          && Option.fold ~none:false
               ~some:(fun text -> match Str.search_forward (Str.regexp_string marker) text 0 with exception Not_found -> false | _ -> true)
               (Tests_project.read project (Tests_case.joined dir file))
        in
        match
          List.mem "pytest.ini" files || List.mem "conftest.py" files || says "pyproject.toml" "[tool.pytest" || says "setup.cfg" "[tool:pytest]"
          || says "tox.ini" "[pytest]"
        with
        | true -> Some dir
        | false -> None)
      project.dirs
  in
  let tested = List.exists (fun (_, files) -> List.exists testing files) project.dirs in
  let roots =
    match (configured, tested) with
    | [], true -> [ "." ]
    | [], false -> []
    | found, _ -> List.filter (fun dir -> not (List.exists (fun other -> other <> dir && Tests_project.under other dir) found)) found
  in
  List.map
    (fun dir ->
      let cases =
        List.concat_map
          (fun (sub, files) ->
            match Tests_project.under dir sub with
            | false -> []
            | true ->
                List.concat_map
                  (fun name ->
                    let file = Tests_case.joined sub name in
                    match (testing name, Tests_project.read project file) with
                    | true, Some text ->
                        let definition = Str.regexp "[ \t]*\\(async[ \t]+\\)?def[ \t]+\\(test[A-Za-z0-9_]*\\)?" in
                        let declaration = Str.regexp "[ \t]*class[ \t]+\\(Test[A-Za-z0-9_]*\\)?" in
                        let named group line = match Str.matched_group group line with exception Not_found -> None | name -> Some name in
                        let step (reading, scopes, found) (index, line) =
                          let after = continued reading line in
                          let indent = String.length line - String.length (Str.replace_first (Str.regexp "[ \t]*") "" line) in
                          let code = match reading with Code -> String.trim line | Quoted _ -> "" in
                          if code = "" || String.contains "#)]}" code.[0] then (after, scopes, found)
                          else
                            let around = List.filter (fun scope -> scope.indent < indent) scopes in
                            let entered holds = { indent; holds } :: around in
                            if Str.string_match declaration line 0 then
                              (after, entered (Option.fold ~none:Nothing ~some:(fun name -> Tests_of name) (named 1 line)), found)
                            else if Str.string_match definition line 0 then
                              let title = named 2 line in
                              let owners = List.fold_left (fun owners scope -> match scope.holds with Tests_of name -> Option.map (List.cons name) owners | Nothing -> None) (Some []) around in
                              let case = Option.bind owners (fun group -> Option.map (fun title -> { Tests_case.file = Some file; group; title; line = Some (index + 1) }) title) in
                              (after, entered Nothing, Option.to_list case @ found)
                            else (after, around, found)
                        in
                        let _, _, found = List.fold_left step (Code, [], []) (List.mapi (fun index line -> (index, line)) (String.split_on_char '\n' text)) in
                        List.rev found
                    | _ -> [])
                  files)
          project.dirs
      in
      { Tests_case.runner = Pytest; dir; cases })
    roots

let command (project : Tests_project.t) (suite : Tests_case.suite) (pick : Tests_case.pick) ~reports (watch : Tests_case.watch) =
  let python =
    Option.value ~default:"python3"
      (List.find_map
         (fun dir -> if Sys.file_exists (Tests_project.absolute project (Tests_case.joined dir ".venv/bin/python")) then Some (Tests_project.absolute project (Tests_case.joined dir ".venv/bin/python")) else None)
         [ suite.dir; "." ])
  in
  let nodes =
    match pick with
    | Everything -> []
    | Cases (case, more) ->
        List.filter_map
          (fun (case : Tests_case.case) ->
            Option.map (fun file -> String.concat "::" ((Tests_project.relative ~dir:suite.dir file :: case.group) @ [ case.title ])) case.file)
          (case :: more)
  in
  match watch with
  | Watching -> Error `Watch_unsupported
  | Once ->
      Ok
        (Printf.sprintf "cd %s && %s -m pytest -v -p no:cacheprovider -o junit_family=xunit1 %s %s" (Filename.quote suite.dir) (Filename.quote python)
           (Filename.quote ("--junitxml=" ^ Filename.concat reports "report.xml"))
           (String.concat " " (List.map Filename.quote nodes)))

let read (project : Tests_project.t) (suite : Tests_case.suite) ~reports ~output =
  let streamed = List.length (List.filter (fun line -> Str.string_match (Str.regexp ".* \\(PASSED\\|FAILED\\|SKIPPED\\|ERROR\\|XFAIL\\|XPASS\\)") line 0) output) in
  ( Option.fold ~none:[]
      ~some:(fun text ->
        List.map
          (fun (testcase : Tests_junit.testcase) ->
            let file = Option.map (Tests_case.joined suite.dir) testcase.file in
            let modular = Option.fold ~none:"" ~some:(fun file -> String.concat "." (String.split_on_char '/' (Filename.remove_extension file))) testcase.file in
            let owner = Option.value ~default:testcase.classname (Tests_text.after ~prefix:(modular ^ ".") testcase.classname) in
            let group = match (owner = testcase.classname && modular <> "", owner) with true, _ | false, "" -> [] | false, owner -> String.split_on_char '.' owner in
            { Tests_case.case = { file; group; title = testcase.name; line = Option.map succ testcase.line }; verdict = testcase.verdict; ms = testcase.ms })
          (Tests_junit.testcases text))
      (Tests_project.read project (Filename.concat reports "report.xml")),
    streamed )
