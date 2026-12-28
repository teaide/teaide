(* What TeaIDE shows of a project's tests is what the framework reported and what the files declare, however the
   report is laid out, wherever it is cut and whatever stands between the declarations. *)
open QCheck2

let word = Gen.(string_size ~gen:(char_range 'a' 'z') (int_range 1 6))

(** A JUnit report as its writers lay it out. *)
module Report = struct
  type verdict = Passed | Skipped | Failed of { message : string; body : string }
  type case = { name : string; owner : string; verdict : verdict; printed : string option }

  (** How one writer spells the same report. *)
  type style = { quote : char; space : string; references : [ `Named | `Decimal | `Hex ]; bodies : [ `Escaped | `Cdata ]; angle : [ `Raw | `Escaped_angle ] }

  let text = Gen.(map (String.concat " ") (list_size (int_range 1 4) (oneof [ word; oneof_list [ "a > b"; "<b>"; "x & y"; "\"q\""; "it's"; "é"; "中😀"; "/"; "a=b"; "-->"; "&amp;"; "</testcase>"; "at least" ] ])))

  let case =
    Gen.(
      map3
        (fun (name, owner) verdict printed -> { name; owner; verdict; printed })
        (pair text word)
        (oneof [ pure Passed; pure Skipped; map2 (fun message body -> Failed { message; body }) text text ])
        (option (oneof [ text; pure "<testcase name=\"no\"/>"; pure "</system-out" ])))

  let style =
    Gen.(
      map3
        (fun (quote, space) (references, bodies) angle -> { quote; space; references; bodies; angle })
        (pair (oneof_list [ '"'; '\'' ]) (oneof_list [ " "; "\n    "; "\t"; "\r\n" ]))
        (pair (oneof_list [ `Named; `Decimal; `Hex ]) (oneof_list [ `Escaped; `Cdata ]))
        (oneof_list [ `Raw; `Escaped_angle ]))

  let written style cases =
    let escaped raw =
      String.concat ""
        (List.map
           (fun c ->
             match (c, style.angle, style.references) with
             | '>', `Raw, _ -> ">"
             | ('<' | '>' | '&' | '"' | '\''), _, `Decimal -> Printf.sprintf "&#%d;" (Char.code c)
             | ('<' | '>' | '&' | '"' | '\''), _, `Hex -> Printf.sprintf "&#x%x;" (Char.code c)
             | '<', _, `Named -> "&lt;"
             | '>', _, `Named -> "&gt;"
             | '&', _, `Named -> "&amp;"
             | '"', _, `Named -> "&quot;"
             | '\'', _, `Named -> "&apos;"
             | c, _, _ -> String.make 1 c)
           (List.of_seq (String.to_seq raw)))
    in
    let body text = match style.bodies with `Escaped -> escaped text | `Cdata -> "<![CDATA[" ^ text ^ "]]>" in
    let attributes = List.map (fun (key, value) -> Printf.sprintf "%s%s=%c%s%c" style.space key style.quote (escaped value) style.quote) in
    let element name given inner =
      Printf.sprintf "<%s%s%s" name (String.concat "" (attributes given)) (match inner with "" -> "/>" | inner -> Printf.sprintf ">%s</%s>" inner name)
    in
    let case { name; owner; verdict; printed } =
      let judged = match verdict with Passed -> "" | Skipped -> "<skipped/>" | Failed { message; body = said } -> element "failure" [ ("message", message) ] (body said) in
      element "testcase" [ ("name", name); ("classname", owner); ("time", "0.012") ] (judged ^ Option.fold ~none:"" ~some:(fun printed -> element "system-out" [] (body printed)) printed)
    in
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<testsuites><testsuite name=\"s\">\n<!-- <testcase name='no'/> -->" ^ String.concat "\n" (List.map case cases) ^ "</testsuite></testsuites>"

  let expected { name; owner; verdict; printed = _ } =
    ( name,
      owner,
      match verdict with
      | Passed -> `Passed
      | Skipped -> `Skipped
      | Failed { message; body } -> `Failed (if String.starts_with ~prefix:message body then body else message ^ "\n" ^ body) )

  let told (case : Tests_junit.testcase) =
    ( case.name, case.classname, match case.verdict with Tests_case.Passed -> `Passed | Skipped -> `Skipped | Failed { message; _ } -> `Failed message )
end

(** A pytest file as people write it. *)
module Python = struct
  type item = Test of string | Class of string * item list | Hidden of string * item list  (** A class or function pytest does not look into. *) | Between of string list | Quoted of string list  (** Lines of a string, which keep no indentation. *)

  let items =
    Gen.(
      sized_size (int_range 0 20) @@ fix (fun self size ->
          let leaf =
            oneof_weighted
              [
                (4, map (fun name -> Test ("test_" ^ name)) word);
                (1, map (fun lines -> Quoted lines) (oneof_list [ [ "s = \"\"\"select"; "from t"; "def test_no():"; "\"\"\"" ]; [ "'''class TestNo:"; " it's \"\"\" '''" ]; [ "s = \"#\\\"\"; t = \"\"\"\"a\"\"\"" ] ]));
                (3, map (fun lines -> Between lines) (oneof_list [ [ "" ]; [ "# def test_no():" ]; [ "@pytest.mark.slow" ]; [ "x = 1" ]; [ "def helper(a):"; "    return a" ] ]));
              ]
          in
          let inner = self (size / 3) in
          list_size (int_range 0 4)
            (match size with
            | 0 -> leaf
            | _ ->
                oneof_weighted
                  [
                    (4, leaf);
                    (2, map2 (fun name items -> Class ("Test" ^ String.capitalize_ascii name, items)) word inner);
                    (1, map2 (fun head items -> Hidden (head, items)) (oneof_list [ "class Helper:"; "def outer():"; "def test_outer():" ]) inner);
                  ])))

  let rec written indent items =
    List.concat_map
      (function
        | Between lines -> List.map (function "" -> "" | line -> indent ^ line) lines
        | Quoted lines -> List.mapi (fun at line -> match at with 0 -> indent ^ line | _ -> line) lines
        | Test name -> [ Printf.sprintf "%sdef %s(self):" indent name; indent ^ "    assert 1 == 1" ]
        | Class (name, items) -> Printf.sprintf "%sclass %s:" indent name :: (written (indent ^ "    ") items @ [ indent ^ "    pass" ])
        | Hidden (head, items) -> (indent ^ head) :: (written (indent ^ "    ") items @ [ indent ^ "    pass" ]))
      items

  let rec declared group line items =
    List.fold_left
      (fun (found, line) item ->
        match item with
        | Between lines | Quoted lines -> (found, line + List.length lines)
        | Test name -> (found @ [ (group, name, line) ], line + 2)
        | Class (name, items) ->
            let inner, next = declared (group @ [ name ]) (line + 1) items in
            (found @ inner, next + 1)
        | Hidden (head, items) ->
            let own = match head with "def test_outer():" -> [ (group, "test_outer", line) ] | _ -> [] in
            (found @ own, line + List.length (written "" [ Hidden (head, items) ])))
      ([], line) items
end

(** A failed inline test as dune prints it: a unified diff of the test's file. *)
module Diff = struct
  type line = Kept of string | Expected of string | Actual of string

  let line =
    Gen.(
      map2
        (fun kind text -> match kind with `Kept -> Kept text | `Expected -> Expected text | `Actual -> Actual text)
        (oneof_list [ `Kept; `Expected; `Actual ])
        (oneof [ word; pure "-- a comment"; pure "++ x"; pure "- a"; pure "let x = 1" ]))

  let written ~at lines =
    let count counted = List.length (List.filter counted lines) in
    Printf.sprintf "@@ -%d,%d +%d,%d @@" at (count (function Kept _ | Expected _ -> true | Actual _ -> false)) at (count (function Kept _ | Actual _ -> true | Expected _ -> false))
    :: List.map (function Kept text -> " " ^ text | Expected text -> "-" ^ text | Actual text -> "+" ^ text) lines
end

let project files =
  let root = Pbt.temp_dir "teaide-reports" in
  List.iter (fun (name, text) -> Out_channel.with_open_bin (Filename.concat root name) (fun channel -> Out_channel.output_string channel text)) files;
  Tests_project.scan root

let () =
  Pbt.run
    [
      Test.make ~name:"a JUnit report gives its tests as they ended, however its writer spells it" ~count:(Pbt.count 1000)
        ~print:(fun (style, cases) -> Report.written style cases)
        Gen.(pair Report.style (list_size (int_range 0 5) Report.case))
        (fun (style, cases) -> List.map Report.told (Tests_junit.testcases (Report.written style cases)) = List.map Report.expected cases);
      Test.make ~name:"a report cut anywhere, or with references to no character, still gives the tests it holds whole" ~count:(Pbt.count 1000)
        ~print:(fun (style, cases, (cut, broken)) -> Printf.sprintf "%d %s %s" cut broken (Report.written style cases))
        Gen.(triple Report.style (list_size (int_range 1 5) Report.case) (pair (int_range 0 2000) (oneof_list [ ""; "&#xD800;"; "&#1114112;"; "&#-5;"; "&#xffffffffffff;"; "&;"; "&#;" ])))
        (fun (style, cases, (cut, broken)) ->
          let report = Report.written style cases in
          let prefix = String.sub report 0 (min cut (String.length report)) in
          let got = List.map Report.told (Tests_junit.testcases prefix) and expected = List.map Report.expected cases in
          let ruined = Report.written style (cases @ [ { name = "last"; owner = "o"; verdict = Passed; printed = None } ]) ^ Printf.sprintf "<testcase name=\"%s\"/>" broken in
          (got = List.filteri (fun at _ -> at < List.length got) expected || Test.fail_report "a test cut off is told as it did not end")
          && List.length (Tests_junit.testcases ruined) = List.length cases + 2);
      Test.make ~name:"a pytest file's tests are listed under their classes, on their lines, whatever its line ends" ~count:(Pbt.count 500)
        ~print:(fun (ending, items) -> String.escaped ending ^ "\n" ^ String.concat "\n" (Python.written "" items))
        Gen.(pair (oneof_list [ "\n"; "\r\n" ]) Python.items)
        (fun (ending, items) ->
          let print = List.map (fun (groups, title, line) -> Printf.sprintf "%d:%s" line (String.concat " > " (groups @ [ title ]))) in
          let found = Tests_python.discover (project [ ("test_it.py", String.concat ending (Python.written "" items)) ]) in
          let got = List.concat_map (fun (suite : Tests_case.suite) -> List.map (fun (case : Tests_case.case) -> (case.group, case.title, Option.get case.line)) suite.cases) found in
          let expected = fst (Python.declared [] 1 items) in
          got = expected || Test.fail_reportf "got\n%s\nnot\n%s" (String.concat "\n" (print got)) (String.concat "\n" (print expected)));
      Test.make ~name:"a failed inline test shows what it expected and what it got, whatever the lines hold" ~count:(Pbt.count 1000)
        ~print:(fun hunks -> String.concat "\n" (List.concat_map (Diff.written ~at:1) hunks))
        Gen.(list_size (int_range 1 3) (list_size (int_range 1 8) Diff.line))
        (fun hunks ->
          let hunks = List.filter (List.exists (function Diff.Kept _ -> false | Expected _ | Actual _ -> true)) hunks in
          let output =
            [ "File \"lib/a.ml\", line 1, characters 0-0:"; "--- a/_build/default/lib/a.ml"; "+++ b/_build/default/lib/a.ml.corrected" ]
            @ List.concat (List.mapi (fun at lines -> Diff.written ~at:((at * 100) + 1) lines) hunks)
            @ [ ""; " a line of the build's own"; "" ]
          in
          let suite = { Tests_case.runner = Dune_inline "a"; dir = "lib"; cases = [] } in
          let outcomes = fst (Tests_dune.read { root = "/"; dirs = [] } suite ~output (Ended 1)) in
          let got = List.map (fun (outcome : Tests_case.outcome) -> match outcome.verdict with Failed { comparison = Some { expected; actual }; _ } -> (expected, actual) | _ -> ("", "")) outcomes in
          let side kept lines = String.concat "\n" (List.filter_map kept lines) in
          let expected =
            List.map
              (fun lines ->
                ( side (function Diff.Kept text | Expected text -> Some text | Actual _ -> None) lines,
                  side (function Diff.Kept text | Actual text -> Some text | Expected _ -> None) lines ))
              hunks
          in
          got = expected || Test.fail_reportf "got %s" (Print.(list (pair string string)) got));
      Test.make ~name:"an inline test is listed by the name its file gives it" ~count:(Pbt.count 300) ~print:Print.(list string)
        Gen.(list_size (int_range 1 5) (map (String.concat " ") (list_size (int_range 1 3) (oneof [ word; oneof_list [ "\"q\""; "é"; "a\\b"; "let%test" ] ]))))
        (fun titles ->
          let quoted title = "\"" ^ String.concat "\\\"" (String.split_on_char '"' (String.concat "\\\\" (String.split_on_char '\\' title))) ^ "\"" in
          let found =
            Tests_dune.discover
              (project
                 [ ("dune-project", "(lang dune 3.0)"); ("dune", "(library (name a) (inline_tests))"); ("a.ml", String.concat "\n" (List.map (fun title -> Printf.sprintf "let%%test %s = true" (quoted title)) titles)) ])
          in
          let got = List.concat_map (fun (suite : Tests_case.suite) -> List.map (fun (case : Tests_case.case) -> case.title) suite.cases) found in
          got = titles || Test.fail_reportf "got %s" (Print.(list string) got));
      Test.make ~name:"a long failure is cut on a whole character" ~count:(Pbt.count 100) ~print:Print.(pair int string)
        Gen.(pair (int_range 0 3) (oneof_list [ "é"; "中"; "😀" ]))
        (fun (shift, character) ->
          let said = String.make shift 'a' ^ String.concat "" (List.init 5000 (fun _ -> character)) in
          let message = Tests_text.message said in
          String.is_valid_utf_8 message && String.starts_with ~prefix:message said);
    ]
