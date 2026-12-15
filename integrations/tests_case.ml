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

(** An outcome as a run's file keeps it. *)
module Kept = struct
  open Jsonkit.Primitives

  type case = {
    group : string list; [@default []]
    title : string;
    file : string option; [@option] [@drop_default]
    line : int option; [@option] [@drop_default]
  }
  [@@deriving json]

  type status = Passed [@name "passed"] | Skipped [@name "skipped"] | Failed [@name "failed"] [@@deriving json] [@@compact_variants]

  type t = {
    case : case;
    status : status;
    message : string option; [@option] [@drop_default]
    expected : string option; [@option] [@drop_default]
    actual : string option; [@option] [@drop_default]
    ms : int option; [@option] [@drop_default]
  }
  [@@deriving json]
end

let outcome_to_json outcome =
  let status, message, comparison =
    match outcome.verdict with
    | Passed -> (Kept.Passed, None, None)
    | Skipped -> (Kept.Skipped, None, None)
    | Failed { message; comparison } -> (Kept.Failed, Some message, comparison)
  in
  Kept.to_json
    {
      case = { group = outcome.case.group; title = outcome.case.title; file = outcome.case.file; line = outcome.case.line };
      status;
      message;
      expected = Option.map (fun compared -> compared.expected) comparison;
      actual = Option.map (fun compared -> compared.actual) comparison;
      ms = outcome.ms;
    }

let outcome_of_json json =
  let ({ case; status; message; expected; actual; ms } : Kept.t) = Kept.of_json json in
  {
    case = { file = case.file; group = case.group; title = case.title; line = case.line };
    verdict =
      (match status with
      | Passed -> Passed
      | Skipped -> Skipped
      | Failed ->
          Failed
            {
              message = Option.value ~default:"" message;
              comparison = Option.bind expected (fun expected -> Option.map (fun actual -> { expected; actual }) actual);
            });
    ms;
  }
