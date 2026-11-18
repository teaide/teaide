(** How a suite's tests are run: a dune test executable or a library's inline tests, a Node runner, pytest, or a build tool that writes JUnit XML. *)
type runner =
  | Dune_test of string  (** A [test] or [tests] stanza's executable, by name. *)
  | Dune_inline of string  (** A library's [inline_tests] (ppx_inline_test, ppx_expect), by library name. *)
  | Vitest
  | Jest
  | Playwright
  | Pytest
  | Gradle
  | Maven

(** One test: its file relative to the project, the groups around it from the outermost, its title, and its line. *)
type case = { file : string option; group : string list; title : string; line : int option }

(** The two values a failed assertion compared. *)
type comparison = { expected : string; actual : string }

(** How one test ended. *)
type verdict = Passed | Skipped | Failed of { message : string; comparison : comparison option }

(** One test's outcome in a run; [ms] when the framework timed it. *)
type outcome = { case : case; verdict : verdict; ms : int option }

(** Tests a framework runs together, from one directory of the project ("." for the root). *)
type suite = { runner : runner; dir : string; cases : case list }

(** Which tests of a suite a run asks for. *)
type pick = Everything | Cases of case * case list

(** Whether a run ends after one pass or keeps rerunning on changes. *)
type watch = Once | Watching

(** Whether a run asks the framework for coverage. *)
type coverage = Uncovered | Covered

(** Whether a job's process still runs, or how it exited. *)
type ending = Going | Ended of int

let framework = function
  | Dune_test _ | Dune_inline _ -> "dune"
  | Vitest -> "vitest"
  | Jest -> "jest"
  | Playwright -> "playwright"
  | Pytest -> "pytest"
  | Gradle | Maven -> "junit"

let joined dir name = if dir = "." || dir = "" then name else dir ^ "/" ^ name

let suite_id suite =
  framework suite.runner ^ ":" ^ match suite.runner with Dune_test name | Dune_inline name -> joined suite.dir name | _ -> suite.dir

let name case = String.concat " > " (case.group @ [ case.title ])
let case_id ~suite case = suite ^ "::" ^ Option.fold ~none:"" ~some:(fun file -> file ^ "::") case.file ^ name case

let outcome_to_json outcome =
  let case = outcome.case in
  `Assoc
    ([
       ( "case",
         `Assoc
           ([ ("group", `List (List.map (fun group -> `String group) case.group)); ("title", `String case.title) ]
           @ Option.fold ~none:[] ~some:(fun file -> [ ("file", `String file) ]) case.file
           @ Option.fold ~none:[] ~some:(fun line -> [ ("line", `Int line) ]) case.line) );
     ]
    @ (match outcome.verdict with
      | Passed -> [ ("status", `String "passed") ]
      | Skipped -> [ ("status", `String "skipped") ]
      | Failed { message; comparison } ->
          [ ("status", `String "failed"); ("message", `String message) ]
          @ Option.fold ~none:[]
              ~some:(fun compared -> [ ("expected", `String compared.expected); ("actual", `String compared.actual) ])
              comparison)
    @ Option.fold ~none:[] ~some:(fun ms -> [ ("ms", `Int ms) ]) outcome.ms)

let outcome_of_json json =
  let open Yojson.Safe.Util in
  let text key = to_string_option (member key json) in
  let case =
    let json = member "case" json in
    Option.map
      (fun title ->
        {
          file = to_string_option (member "file" json);
          group = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "group" json)));
          title;
          line = to_int_option (member "line" json);
        })
      (to_string_option (member "title" json))
  in
  Option.bind case (fun case ->
      Option.map
        (fun verdict -> { case; verdict; ms = to_int_option (member "ms" json) })
        (match text "status" with
        | Some "passed" -> Some Passed
        | Some "skipped" -> Some Skipped
        | Some "failed" ->
            Some
              (Failed
                 {
                   message = Option.value ~default:"" (text "message");
                   comparison =
                     Option.bind (text "expected") (fun expected -> Option.map (fun actual -> { expected; actual }) (text "actual"));
                 })
        | Some _ | None -> None))
