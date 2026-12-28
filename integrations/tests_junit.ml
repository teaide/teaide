(** One [testcase] of a JUnit XML report, as the report states it. *)
type testcase = { name : string; classname : string; file : string option; line : int option; ms : int option; verdict : Tests_case.verdict }

let testcases text =
  let n = String.length text in
  let decoded raw =
    let character code = if Uchar.is_valid code then Uchar.of_int code else Uchar.rep in
    let buffer = Buffer.create (String.length raw) in
    let rec walk i =
      if i < String.length raw then
        match (raw.[i], String.index_from_opt raw i ';') with
        | '&', Some close when close - i <= 10 ->
            let entity = String.sub raw (i + 1) (close - i - 1) in
            (match (entity, Tests_text.after ~prefix:"#x" entity, Tests_text.after ~prefix:"#" entity) with
            | "lt", _, _ -> Buffer.add_char buffer '<'
            | "gt", _, _ -> Buffer.add_char buffer '>'
            | "amp", _, _ -> Buffer.add_char buffer '&'
            | "quot", _, _ -> Buffer.add_char buffer '"'
            | "apos", _, _ -> Buffer.add_char buffer '\''
            | _, Some hex, _ -> Option.iter (fun code -> Buffer.add_utf_8_uchar buffer (character code)) (int_of_string_opt ("0x" ^ hex))
            | _, None, Some decimal -> Option.iter (fun code -> Buffer.add_utf_8_uchar buffer (character code)) (int_of_string_opt decimal)
            | _, None, None -> Buffer.add_string buffer ("&" ^ entity ^ ";"));
            walk (close + 1)
        | c, _ ->
            Buffer.add_char buffer c;
            walk (i + 1)
    in
    walk 0;
    Buffer.contents buffer
  in
  let find needle from =
    let size = String.length needle in
    let rec at i = if i + size > n then None else if String.sub text i size = needle then Some i else at (i + 1) in
    at from
  in
  let tag start =
    let rec ending i =
      if i >= n then None
      else match text.[i] with '>' -> Some i | ('"' | '\'') as quote -> Option.bind (String.index_from_opt text (i + 1) quote) (fun closed -> ending (closed + 1)) | _ -> ending (i + 1)
    in
    let read close =
      let inside = String.sub text (start + 1) (close - start - 1) in
      let closing = String.length inside > 0 && inside.[0] = '/' in
      let empty = String.length inside > 0 && inside.[String.length inside - 1] = '/' in
      let inside = if empty then String.sub inside 0 (String.length inside - 1) else inside in
      let name = Option.value ~default:"" (List.nth_opt (Str.split (Str.regexp "[ \t\r\n]+") (if closing then String.sub inside 1 (String.length inside - 1) else inside)) 0) in
      let attributes =
        let pairs = Str.regexp "\\([A-Za-z_:][-A-Za-z0-9_:.]*\\)[ \t\r\n]*=[ \t\r\n]*\\(\"\\([^\"]*\\)\"\\|'\\([^']*\\)'\\)" in
        let rec collect i acc =
          match Str.search_forward pairs inside i with
          | exception Not_found -> List.rev acc
          | _ ->
              let value = try Str.matched_group 3 inside with Not_found -> Str.matched_group 4 inside in
              collect (Str.match_end ()) ((Str.matched_group 1 inside, decoded value) :: acc)
        in
        collect 0 []
      in
      (name, attributes, (if closing then `Closing else if empty then `Empty else `Opening), close + 1)
    in
    Option.map read (ending (start + 1))
  in
  let cdata = Str.string_match (Str.regexp_string "<![CDATA[") text in
  let rec walk i current acc =
    match find "<" i with
    | None -> List.rev acc
    | Some start when start + 3 < n && String.sub text start 4 = "<!--" -> walk (Option.fold ~none:n ~some:(fun e -> e + 3) (find "-->" start)) current acc
    | Some start when cdata start ->
        let close = Option.value ~default:n (find "]]>" start) in
        let body = String.sub text (start + 9) (close - start - 9) in
        walk (close + 3) (Option.map (fun (case, kind, message, collected) -> (case, kind, message, collected ^ body)) current) acc
    | Some start when start + 1 < n && (text.[start + 1] = '?' || text.[start + 1] = '!') -> walk (Option.fold ~none:n ~some:(fun e -> e + 1) (find ">" start)) current acc
    | Some start -> (
        let collected = decoded (String.sub text i (start - i)) in
        let current = Option.map (fun (case, kind, message, body) -> (case, kind, message, body ^ collected)) current in
        let finished (case, kind, message, body) =
          {
            case with
            verdict =
              (match kind with
              | `Passed -> Tests_case.Passed
              | `Skipped -> Skipped
              | `Failed ->
                  let body = Tests_text.stripped body in
                  let raw =
                    match (String.trim message, body) with
                    | "", _ -> body
                    | _, "" -> message
                    | trimmed, _ when String.starts_with ~prefix:trimmed body -> body
                    | _ -> message ^ "\n" ^ body
                  in
                  Failed { message = Tests_text.message raw; comparison = Tests_text.compared raw });
          }
        in
        match tag start with
        | None -> List.rev acc
        | Some (name, attributes, shape, next) -> (
            let attribute key = List.assoc_opt key attributes in
            match (name, shape, current) with
            | "testcase", (`Opening | `Empty), _ ->
                let case =
                  {
                    name = Option.value ~default:"" (attribute "name");
                    classname = Option.value ~default:"" (attribute "classname");
                    file = attribute "file";
                    line = Option.bind (attribute "line") int_of_string_opt;
                    ms = Option.map (fun seconds -> Duration.to_ms (Duration.of_seconds seconds)) (Option.bind (attribute "time") float_of_string_opt);
                    verdict = Passed;
                  }
                in
                let acc = Option.fold ~none:acc ~some:(fun open_case -> finished open_case :: acc) current in
                (match shape with `Empty -> walk next None (finished (case, `Passed, "", "") :: acc) | `Opening | `Closing -> walk next (Some (case, `Passed, "", "")) acc)
            | "testcase", `Closing, Some open_case -> walk next None (finished open_case :: acc)
            | ("failure" | "error"), (`Opening | `Empty), Some (case, _, _, _) -> walk next (Some (case, `Failed, Option.value ~default:"" (attribute "message"), "")) acc
            | "skipped", (`Opening | `Empty), Some (case, kind, message, body) -> walk next (Some (case, (match kind with `Failed -> `Failed | `Passed | `Skipped -> `Skipped), message, body)) acc
            | ("system-out" | "system-err"), `Opening, Some (case, kind, message, body) ->
                let rec closing i =
                  match find "<" i with
                  | None -> n
                  | Some at when cdata at -> Option.fold ~none:n ~some:closing (find "]]>" at)
                  | Some at when Str.string_match (Str.regexp_string ("</" ^ name)) text at -> at
                  | Some at -> closing (at + 1)
                in
                walk (closing next) (Some (case, kind, message, body)) acc
            | _, _, current -> walk next current acc))
  in
  walk 0 None []

let discover (project : Tests_project.t) =
  let builds =
    List.filter_map
      (fun (dir, files) ->
        List.find_map
          (fun (marker, runner) -> if List.mem marker files then Some (dir, runner) else None)
          [ ("build.gradle", Tests_case.Gradle); ("build.gradle.kts", Tests_case.Gradle); ("pom.xml", Tests_case.Maven) ])
      project.dirs
  in
  List.filter_map
    (fun (dir, runner) ->
      match List.exists (fun (other, _) -> other <> dir && Tests_project.under other dir) builds with
      | true -> None
      | false ->
          let cases =
            List.concat_map
              (fun (sub, files) ->
                match Tests_project.under dir sub && List.mem "test" (String.split_on_char '/' sub) with
                | false -> []
                | true ->
                    List.concat_map
                      (fun file ->
                        match (Filename.extension file, Tests_project.read project (Tests_case.joined sub file)) with
                        | (".java" | ".kt"), Some text ->
                            let lines = Array.of_list (String.split_on_char '\n' text) in
                            let method_name = Str.regexp ".*\\(void\\|fun\\)[ \t]+\\(`[^`]+`\\|[A-Za-z_][A-Za-z0-9_]*\\)[ \t]*(" in
                            List.concat
                              (List.mapi
                                 (fun index line ->
                                   match String.trim line with
                                   | "@Test" | "@org.junit.Test" | "@org.junit.jupiter.api.Test" ->
                                       Option.to_list
                                         (List.find_map
                                            (fun step ->
                                              let candidate = lines.(index + step + 1) in
                                              if Str.string_match method_name candidate 0 then
                                                let title = Str.matched_group 2 candidate in
                                                Some
                                                  {
                                                    Tests_case.file = Some (Tests_case.joined sub file);
                                                    group = [ Filename.remove_extension file ];
                                                    title = String.concat "" (String.split_on_char '`' title);
                                                    line = Some (index + step + 2);
                                                  }
                                              else None)
                                            (List.init (min 4 (Array.length lines - index - 1)) Fun.id))
                                   | _ -> [])
                                 (Array.to_list lines))
                        | _ -> [])
                      files)
              project.dirs
          in
          Some { Tests_case.runner; dir; cases })
    builds

let command (project : Tests_project.t) (suite : Tests_case.suite) (watch : Tests_case.watch) =
  match (suite.runner, watch) with
  | Gradle, Once ->
      let wrapper = List.mem "gradlew" (Tests_project.files project suite.dir) in
      Ok (Printf.sprintf "cd %s && %s --continue cleanTest test" (Filename.quote suite.dir) (if wrapper then "./gradlew" else "gradle"))
  | Maven, Once -> Ok (Printf.sprintf "cd %s && mvn -B test" (Filename.quote suite.dir))
  | (Gradle | Maven), Watching | (Dune_test _ | Dune_inline _ | Vitest | Jest | Playwright | Pytest), _ -> Error `Watch_unsupported

let read (project : Tests_project.t) (suite : Tests_case.suite) ~since =
  let folder = match suite.runner with Maven -> [ "target"; "surefire-reports" ] | _ -> [ "build"; "test-results"; "test" ] in
  let reports =
    List.concat_map
      (fun (dir, _) ->
        match Tests_project.under suite.dir dir with
        | false -> []
        | true ->
            let path = List.fold_left Tests_case.joined dir folder in
            let absolute = Tests_project.absolute project path in
            List.filter_map
              (fun name ->
                let file = Filename.concat absolute name in
                match (Filename.check_suffix name ".xml", Unix.stat file) with
                | true, { Unix.st_mtime; _ } when st_mtime >= since -> Some (Tests_case.joined path name)
                | _ -> None
                | exception Unix.Unix_error _ -> None)
              (match Sys.readdir absolute with exception Sys_error _ -> [] | names -> List.sort compare (Array.to_list names)))
      project.dirs
  in
  List.concat_map
    (fun report ->
      List.map
        (fun (testcase : testcase) ->
          let short = List.nth (List.rev (String.split_on_char '.' testcase.classname)) 0 in
          let title = if String.ends_with ~suffix:"()" testcase.name then String.sub testcase.name 0 (String.length testcase.name - 2) else testcase.name in
          let known = List.find_opt (fun (case : Tests_case.case) -> case.group = [ short ] && case.title = title) suite.cases in
          {
            Tests_case.case = Option.value ~default:{ Tests_case.file = None; group = [ short ]; title; line = None } known;
            verdict = testcase.verdict;
            ms = testcase.ms;
          })
        (Option.fold ~none:[] ~some:testcases (Tests_project.read project report)))
    reports
