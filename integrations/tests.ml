open Jsonkit.Primitives

(** Why a tests call failed. *)
type error =
  | Unknown_run of string
  | Unknown_test of string  (** An id that names no suite and no test. *)
  | Nothing_to_run of string  (** A path with no suite or test under it. *)
  | Watch_unsupported of string  (** The suite's framework cannot rerun on changes. *)
  | Watch_needs_one_suite of int  (** How many suites a watching run would have taken. *)
  | Not_running of string
  | No_coverage of string

(** Why a job ended without outcomes. *)
type breakage =
  | Silent of { exit : int; output : string list }  (** It exited without a single test outcome, as on a build error. *)
  | Unstartable of string  (** The system refused to start it; the system's own text. *)

(** Where one suite's job of a run stands. *)
type stage =
  | Waiting
  | Going of Terminal.Process.t
  | Done of Tests_case.outcome list
  | Broke of breakage
  | Cancelled  (** The run was stopped before the job started. *)

(** One suite's share of a run: what it runs, where it leaves reports, and when it started. *)
type job = {
  project : Tests_project.t;
  suite : Tests_case.suite;
  pick : Tests_case.pick;
  command : string;
  reports : string;
  mutable stage : stage;
  mutable since : float;
  mutable heard : Tests_case.outcome list;  (** What the job reported so far; a watching job's later passes update it. *)
}

(** Whether a run was asked to stop. *)
type halt = Go | Halt

(** A run in progress. *)
type run = { id : string; started : float; watch : Tests_case.watch; jobs : job list; mutable halt : halt }

(** How a run stands as a whole. *)
type state =
  | Running [@name "running"]
  | Watching [@name "watching"]
  | Passed [@name "passed"]
  | Failed [@name "failed"]
  | Errored [@name "errored"]
  | Stopped [@name "stopped"]
[@@deriving json, jsonschema] [@@compact_variants]

(** Why a job ended without outcomes, as a run's file and an answer say it. *)
module Broken = struct
  type code = No_results [@name "no_results"] | Unstartable [@name "unstartable"] [@@deriving json] [@@compact_variants]

  type t = {
    suite : string;
    code : code;
    exit_code : int option; [@key "exitCode"] [@option] [@drop_default]
    output : string list option; [@option] [@drop_default]
    error : string option; [@option] [@drop_default]
  }
  [@@deriving json]
end

(** A run's coverage in total: each measure in percent, and how many lines of all were covered. *)
type total = {
  lines : float;
  covered_lines : int; [@key "coveredLines"]
  total_lines : int; [@key "totalLines"]
  statements : float;
  functions : float;
  branches : float;
}
[@@deriving json]

(** One file's coverage, each measure in percent. *)
type covered = { path : string; lines : float; statements : float; functions : float; branches : float } [@@deriving json]

(** What a run with coverage measured. *)
type coverage = { total : total; files : covered list } [@@deriving json]

(** A run as it can be shown and kept: everything known about it at one moment. *)
type snapshot = {
  run : string;
  started : float;
  ms : int;
  state : state;
  suites : string list;
  outcomes : (string * Tests_case.outcome) list;  (** Each outcome with its suite's id. *)
  breakages : (string * breakage) list;
  finished : int;  (** How many tests ended so far. *)
  total : int option;  (** How many tests the run takes, when known beforehand. *)
  coverage : coverage option;
}

(** A run the server knows: still going, or kept after it ended. *)
type entry = Live of run | Kept of snapshot

(** A suite's outcome as a run's file keeps it. *)
type kept_outcome = { suite : string; outcome : Tests_case.outcome } [@@deriving json]

(** A run as its file keeps it. *)
type kept = {
  run : string;
  started : float; [@default 0.]
  ms : int; [@default 0]
  state : state;
  suites : string list; [@default []]
  outcomes : kept_outcome Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
  breakages : Broken.t Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
  finished : int; [@default 0]
  total : int option; [@option] [@drop_default]
  coverage : coverage option; [@option] [@drop_default]
}
[@@deriving json]

(** What a coverage summary counts of one measure. *)
type count = { covered : int; [@default 0] total : int [@default 0] } [@@deriving of_json]

(** A coverage summary's counts of one file, or of them all. *)
type counts = {
  lines : count; [@default { covered = 0; total = 0 }]
  statements : count; [@default { covered = 0; total = 0 }]
  functions : count; [@default { covered = 0; total = 0 }]
  branches : count; [@default { covered = 0; total = 0 }]
}
[@@deriving of_json]

(** What a coverage summary counts of all its files together. *)
type summary = { total : counts option [@option] } [@@deriving of_json]

(** A test as discovery lists it. *)
type found = { id : string; name : string; path : string option; [@option] [@drop_default] line : int option [@option] [@drop_default] } [@@deriving to_json, jsonschema]

(** A suite as discovery lists it. *)
type suite = { id : string; framework : string; path : string; tests : found list } [@@deriving to_json, jsonschema]

type discovered = { suites : suite list } [@@deriving to_json, jsonschema]

(** What to run. *)
type asked = {
  ids : Derived.Texts.t option; [@option] [@description "Suite or test ids to run"]
  path : string option; [@option] [@description "Run the suites and tests under this folder or file"]
  watch : Derived.Flag.t option; [@option] [@description "Keep running and rerun on changes"]
  coverage : Derived.Flag.t option; [@option] [@description "Measure coverage"]
}
[@@deriving of_json, jsonschema]

(** A run started or stopped. *)
type started = { run : string; state : state; suites : string list } [@@deriving to_json]

type stopped = { run : string; state : state } [@@deriving to_json]

(** A run in the list of recent runs. *)
type listed = {
  id : string;
  state : state;
  started_at : string; [@key "startedAt"]
  duration_ms : int; [@key "durationMs"]
  passed : int;
  failed : int;
  skipped : int;
  finished : int; [@key "done"]
  total : int option; [@option] [@drop_default]
  suites : int;
}
[@@deriving to_json, jsonschema]

type runs = { runs : listed list } [@@deriving to_json, jsonschema]

(** One test's result in a run. *)
type reported = {
  id : string;
  name : string;
  suite : string;
  status : Tests_case.Kept.status;
  duration_ms : int option; [@key "durationMs"] [@option] [@drop_default]
  message : string option; [@option] [@drop_default]
  expected : string option; [@option] [@drop_default]
  actual : string option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  line : int option; [@option] [@drop_default]
}
[@@deriving to_json]

(** One run's results. *)
type results = {
  run : string;
  state : state;
  started_at : string; [@key "startedAt"]
  duration_ms : int; [@key "durationMs"]
  passed : int;
  failed : int;
  skipped : int;
  finished : int; [@key "done"]
  total : int option; [@option] [@drop_default]
  results : reported list;
  errors : Broken.t list option; [@option] [@drop_default]
}
[@@deriving to_json]

(** A run's coverage, with the run. *)
type measured = { run : string; total : total; files : covered list } [@@deriving to_json]

(** A run to look at. *)
type named = { run : string [@description "A run id from tests_run or tests_runs, or \"latest\""] } [@@deriving of_json, jsonschema]

(** A run to stop or measure. *)
type wanted = { run : string [@description "The run id, or \"latest\""] } [@@deriving of_json, jsonschema]

let servers : (string * (unit -> Tool.t list)) list =
  [
    ( "tests",
      fun () ->
        let root = Sys.getcwd () in
        let store = List.fold_left Filename.concat root [ ".teaide"; "tests"; "runs" ] in
        let lock = Mutex.create () in
        let capacity = 50000 and kept = 50 in
        let failure = function
          | `Tests (Unknown_run run) -> Tool.unknown "run" (`Named run)
          | `Tests (Unknown_test id) -> Tool.unknown "test" (`Named id)
          | `Tests (Nothing_to_run path) -> { Tool.code = "nothing_to_run"; id = Tool.Named path; text = "No tests under " ^ path }
          | `Tests (Watch_unsupported suite) -> { Tool.code = "watch_unsupported"; id = Tool.Named suite; text = "Cannot watch " ^ suite }
          | `Tests (Watch_needs_one_suite count) -> { Tool.code = "watch_needs_one_suite"; id = Tool.Numbered count; text = "Watch one suite at a time" }
          | `Tests (Not_running run) -> { Tool.code = "not_running"; id = Tool.Named run; text = "Not running: " ^ run }
          | `Tests (No_coverage run) -> { Tool.code = "no_coverage"; id = Tool.Named run; text = "No coverage for " ^ run }
        in
        let stamp time =
          let at = Unix.gmtime time in
          Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
        in
        let broken (suite, breakage) : Broken.t =
          match breakage with
          | Silent { exit; output } -> { suite; code = No_results; exit_code = Some exit; output = Some output; error = None }
          | Unstartable text -> { suite; code = Unstartable; exit_code = None; output = None; error = Some text }
        in
        let persist (snapshot : snapshot) =
          let rec made dir = if not (Sys.file_exists dir) then (made (Filename.dirname dir); try Sys.mkdir dir 0o755 with Sys_error _ -> ()) in
          made store;
          let path = Filename.concat store (snapshot.run ^ ".json") in
          try
            Yojson.Basic.to_file (path ^ ".part")
              (kept_to_json
                 {
                   run = snapshot.run;
                   started = snapshot.started;
                   ms = snapshot.ms;
                   state = snapshot.state;
                   suites = snapshot.suites;
                   outcomes = Sifted (List.map (fun (suite, outcome) -> { suite; outcome }) snapshot.outcomes);
                   breakages = Sifted (List.map broken snapshot.breakages);
                   finished = snapshot.finished;
                   total = snapshot.total;
                   coverage = snapshot.coverage;
                 });
            Sys.rename (path ^ ".part") path
          with Sys_error _ -> ()
        in
        let entries =
          let restored ({ run; started; ms; state; suites; outcomes = Sifted outcomes; breakages = Sifted breakages; finished; total; coverage } : kept) : snapshot =
            {
              run;
              started;
              ms;
              state = (match state with Running | Watching -> Stopped | Passed | Failed | Errored | Stopped -> state);
              suites;
              outcomes = List.map (fun { suite; outcome } -> (suite, outcome)) outcomes;
              breakages =
                List.map
                  (fun ({ suite; code; exit_code; output; error } : Broken.t) ->
                    ( suite,
                      match code with
                      | No_results -> Silent { exit = Option.value ~default:0 exit_code; output = Option.value ~default:[] output }
                      | Unstartable -> Unstartable (Option.value ~default:"" error) ))
                  breakages;
              finished;
              total;
              coverage;
            }
          in
          ref
            (List.map
               (fun (snapshot : snapshot) -> (snapshot.run, Kept snapshot))
               (List.sort
                  (fun (a : snapshot) (b : snapshot) -> compare b.started a.started)
                  (List.filter_map
                     (fun name ->
                       match Filename.check_suffix name ".json" with
                       | false -> None
                       | true -> (
                           match In_channel.with_open_bin (Filename.concat store name) In_channel.input_all with
                           | exception Sys_error _ -> None
                           | text -> Result.to_option (Result.map restored (Derived.parsed kept_of_json text))))
                     (match Sys.readdir store with exception Sys_error _ -> [] | names -> Array.to_list names))))
        in
        let heard (job : job) fresh =
          let suite = Tests_case.suite_id job.suite in
          let fresh =
            match job.pick with
            | Everything -> fresh
            | Cases (case, more) ->
                let picked = List.map (Tests_case.case_id ~suite) (case :: more) in
                List.filter
                  (fun (outcome : Tests_case.outcome) ->
                    List.mem (Tests_case.case_id ~suite outcome.case) picked || match outcome.verdict with Skipped -> false | Passed | Failed _ -> true)
                  fresh
          in
          let updated =
            List.map (fun (old : Tests_case.outcome) -> Option.value ~default:old (List.find_opt (fun (outcome : Tests_case.outcome) -> Tests_case.case_id ~suite outcome.case = Tests_case.case_id ~suite old.case) fresh)) job.heard
          in
          let merged = updated @ List.filter (fun (outcome : Tests_case.outcome) -> not (List.exists (fun (old : Tests_case.outcome) -> Tests_case.case_id ~suite old.case = Tests_case.case_id ~suite outcome.case) job.heard)) fresh in
          job.heard <- merged;
          merged
        in
        let failing (outcome : Tests_case.outcome) = match outcome.verdict with Failed _ -> true | Passed | Skipped -> false in
        let observed (run : run) : snapshot =
          let seen =
            List.map
              (fun (job : job) ->
                let suite = Tests_case.suite_id job.suite in
                match job.stage with
                | Waiting | Cancelled -> (suite, [], [], 0)
                | Broke breakage -> (suite, [], [ (suite, breakage) ], 0)
                | Done outcomes -> (suite, outcomes, [], List.length outcomes)
                | Going process -> (
                    let fresh, streamed =
                      Tests_adapter.read job.project job.suite ~reports:job.reports ~since:job.since ~output:(Terminal.Process.tail process capacity) Going
                    in
                    let outcomes = heard job fresh in
                    match run.watch with
                    | Once -> (suite, outcomes, [], max streamed (List.length outcomes))
                    | Watching -> (suite, outcomes, [], List.length outcomes)))
              run.jobs
          in
          let counts = Hashtbl.create 64 in
          let outcomes =
            List.concat_map
              (fun (suite, outcomes, _, _) ->
                List.map
                  (fun (outcome : Tests_case.outcome) ->
                    let id = Tests_case.case_id ~suite outcome.case in
                    let count = 1 + Option.value ~default:0 (Hashtbl.find_opt counts id) in
                    Hashtbl.replace counts id count;
                    match count with
                    | 1 -> (suite, outcome)
                    | _ -> (suite, { outcome with case = { outcome.case with title = Printf.sprintf "%s (%d)" outcome.case.title count } }))
                  outcomes)
              seen
          in
          let breakages = List.concat_map (fun (_, _, broken, _) -> broken) seen in
          let going = List.exists (fun (job : job) -> match job.stage with Waiting | Going _ -> true | Done _ | Broke _ | Cancelled -> false) run.jobs in
          let sizes = List.map (fun (job : job) -> match job.pick with Everything -> List.length job.suite.cases | Cases (_, more) -> 1 + List.length more) run.jobs in
          {
            run = run.id;
            started = run.started;
            ms = Duration.to_ms (Duration.between run.started (Unix.gettimeofday ()));
            state =
              (match (run.halt, going, run.watch) with
              | Halt, _, _ -> Stopped
              | Go, true, Once -> Running
              | Go, true, Watching -> Watching
              | Go, false, _ when List.exists (fun (_, outcome) -> failing outcome) outcomes -> Failed
              | Go, false, _ when breakages <> [] -> Errored
              | Go, false, _ -> Passed);
            suites = List.map (fun (job : job) -> Tests_case.suite_id job.suite) run.jobs;
            outcomes;
            breakages;
            finished = List.fold_left (fun sum (_, _, _, count) -> sum + count) 0 seen;
            total = (if List.mem 0 sizes then None else Some (List.fold_left ( + ) 0 sizes));
            coverage = None;
          }
        in
        let measured (run : run) =
          let summaries =
            List.filter_map
              (fun (job : job) ->
                match In_channel.with_open_bin (List.fold_left Filename.concat job.reports [ "coverage"; "coverage-summary.json" ]) In_channel.input_all with
                | exception Sys_error _ -> None
                | text ->
                    Result.to_option
                      (Result.map
                         (fun (summary, Derived.Keyed.Keyed files) -> (job, summary, files))
                         (Derived.parsed (fun json -> (summary_of_json json, Derived.Keyed.of_json counts_of_json json)) text)))
              run.jobs
          in
          let percent { covered; total } = if total = 0 then 100. else Float.round (float_of_int covered *. 10000. /. float_of_int total) /. 100. in
          let none = { covered = 0; total = 0 } in
          let summed measure =
            List.fold_left
              (fun sum (_, ({ total = all } : summary), _) ->
                let { covered; total } = Option.fold ~none ~some:measure all in
                { covered = sum.covered + covered; total = sum.total + total })
              none summaries
          in
          match summaries with
          | [] -> None
          | _ ->
              let lines = summed (fun counts -> counts.lines) in
              Some
                {
                  total =
                    {
                      lines = percent lines;
                      covered_lines = lines.covered;
                      total_lines = lines.total;
                      statements = percent (summed (fun counts -> counts.statements));
                      functions = percent (summed (fun counts -> counts.functions));
                      branches = percent (summed (fun counts -> counts.branches));
                    };
                  files =
                    List.concat_map
                      (fun (job, _, files) ->
                        List.filter_map
                          (fun (path, (counts : counts)) ->
                            match path with
                            | "total" -> None
                            | _ ->
                                Some
                                  {
                                    path = Tests_project.of_absolute job.project path;
                                    lines = percent counts.lines;
                                    statements = percent counts.statements;
                                    functions = percent counts.functions;
                                    branches = percent counts.branches;
                                  })
                          files)
                      summaries;
                }
        in
        let execute (run : run) =
          List.iter
            (fun (job : job) ->
              let started =
                Mutex.protect lock (fun () ->
                    match run.halt with
                    | Halt ->
                        job.stage <- Cancelled;
                        None
                    | Go -> (
                        job.since <- Unix.gettimeofday ();
                        match
                          Result.bind
                            (Terminal.Process.ordered ~name:(run.id ^ " " ^ Tests_case.suite_id job.suite) ~command:job.command)
                            (fun (order : Terminal.Process.order) -> Terminal.Process.start ~lines:capacity ~root ~id:order.name Session.Pipe order)
                        with
                        | Ok process ->
                            job.stage <- Going process;
                            Some process
                        | Error (`Session (Session.Unstartable error)) ->
                            job.stage <- Broke (Unstartable (Unix.error_message error));
                            None
                        | Error (`Session (Session.Not_running | Session.Not_a_terminal) | `Terminal _) ->
                            job.stage <- Broke (Unstartable job.command);
                            None))
              in
              Option.iter
                (fun process ->
                  let rec ended () =
                    match (Terminal.Process.view process).state with
                    | Exited code | Failed code -> code
                    | Running | Stopping ->
                        Thread.delay 0.2;
                        ended ()
                  in
                  let code = ended () in
                  let output = Terminal.Process.tail process capacity in
                  let fresh, _ = Tests_adapter.read job.project job.suite ~reports:job.reports ~since:job.since ~output (Ended code) in
                  Mutex.protect lock (fun () ->
                      let outcomes = match fresh with [] -> [] | _ -> heard job fresh in
                      job.stage <-
                        (match (outcomes, code) with
                        | [], 0 -> Done []
                        | [], code -> Broke (Silent { exit = code; output = List.filteri (fun i _ -> i >= List.length output - 80) output })
                        | outcomes, _ -> Done outcomes)))
                started)
            run.jobs;
          let snapshot = Mutex.protect lock (fun () -> { (observed run) with coverage = measured run }) in
          persist snapshot;
          Mutex.protect lock (fun () ->
              entries := List.map (fun (id, entry) -> (id, if id = run.id then Kept snapshot else entry)) !entries;
              List.iteri
                (fun index (id, _) ->
                  if index >= kept then begin
                    (try Sys.remove (Filename.concat store (id ^ ".json")) with Sys_error _ -> ());
                    ignore (Sys.command (Filename.quote_command "rm" [ "-rf"; Filename.concat store id ]))
                  end)
                !entries;
              entries := List.filteri (fun index _ -> index < kept) !entries)
        in
        let snapshots () = Mutex.protect lock (fun () -> List.map (fun (_, entry) -> match entry with Live run -> observed run | Kept snapshot -> snapshot) !entries) in
        let discovered () =
          let project = Tests_project.scan root in
          let earlier = snapshots () in
          ( project,
            List.map
              (fun (suite : Tests_case.suite) ->
                let id = Tests_case.suite_id suite in
                let known = List.map (Tests_case.case_id ~suite:id) suite.cases in
                let previous =
                  Option.value ~default:[]
                    (List.find_map
                       (fun (snapshot : snapshot) ->
                         match List.filter_map (fun (owner, (outcome : Tests_case.outcome)) -> if owner = id then Some outcome.case else None) snapshot.outcomes with
                         | [] -> None
                         | cases -> Some cases)
                       earlier)
                in
                { suite with cases = suite.cases @ List.filter (fun case -> not (List.mem (Tests_case.case_id ~suite:id case) known)) previous })
              (Tests_adapter.discover project) )
        in
        let found wanted =
          Mutex.protect lock (fun () ->
              let entry = match wanted with "latest" -> List.nth_opt !entries 0 | _ -> Option.map (fun entry -> (wanted, entry)) (List.assoc_opt wanted !entries) in
              Option.to_result ~none:(`Tests (Unknown_run wanted))
                (Option.map (fun (_, entry) -> match entry with Live run -> (Some run, observed run) | Kept snapshot -> (None, snapshot)) entry))
        in
        let counted (snapshot : snapshot) wanted = List.length (List.filter (fun (_, (outcome : Tests_case.outcome)) -> wanted outcome.verdict) snapshot.outcomes) in
        let passed = function Tests_case.Passed -> true | Skipped | Failed _ -> false in
        let failed = function Tests_case.Failed _ -> true | Passed | Skipped -> false in
        let skipped = function Tests_case.Skipped -> true | Passed | Failed _ -> false in
        [
          Tool.typed ~name:"tests_discover" ~answer:discovered_jsonschema
            ~about:
              "The project's tests, found without running them: dune test stanzas and inline tests (ppx_inline_test, ppx_expect), Vitest, Jest, \
               Playwright, pytest, and Gradle or Maven through their JUnit XML. Each suite lists its tests with file and line; tests only a run can \
               name (a dune test's ok/FAIL lines, Alcotest cases) appear once the suite has run. Pass suite or test ids to tests_run."
            Reads Derived.nothing discovered_to_json (fun () ->
              let _, suites = discovered () in
              Ok
                {
                  suites =
                    List.map
                      (fun (suite : Tests_case.suite) ->
                        let id = Tests_case.suite_id suite in
                        {
                          id;
                          framework = Tests_case.framework suite.runner;
                          path = suite.dir;
                          tests =
                            List.map
                              (fun (case : Tests_case.case) ->
                                ({ id = Tests_case.case_id ~suite:id case; name = Tests_case.name case; path = case.file; line = case.line } : found))
                              suite.cases;
                        })
                      suites;
                });
          Tool.typed ~name:"tests_run"
            ~about:
              "Run tests in the background and answer at once with the run id. Without arguments it runs every suite; ids (suite or test ids from \
               tests_discover or tests_results) or path (a folder or file) narrow it. To rerun failures, pass the ids of the failed results. watch keeps \
               one suite running and rerunning on changes (dune tests and Vitest); coverage asks Vitest (with a coverage provider) or Jest for coverage. \
               Follow the run with tests_results {run}, stop it with tests_stop."
            Changes { schema = asked_jsonschema; of_json = asked_of_json } started_to_json (fun (asked : asked) ->
              let ids = Option.fold ~none:[] ~some:(fun (Derived.Texts.Texts ids) -> ids) asked.ids in
              let path =
                Option.map
                  (fun path ->
                    let path = if Filename.is_relative path then path else Option.value ~default:path (Tests_text.after ~prefix:(root ^ "/") path) in
                    let path = Option.value ~default:path (Tests_text.after ~prefix:"./" path) in
                    if String.length path > 1 && String.ends_with ~suffix:"/" path then String.sub path 0 (String.length path - 1) else path)
                  (match asked.path with Some "" -> None | given -> given)
              in
              let project, suites = discovered () in
              let by_id =
                List.fold_left
                  (fun picked id ->
                    Result.bind picked (fun picked ->
                        match
                          List.find_map
                            (fun (suite : Tests_case.suite) ->
                              let owner = Tests_case.suite_id suite in
                              if owner = id then Some (suite, None)
                              else if String.starts_with ~prefix:(owner ^ "::") id then
                                Some (suite, Some (List.find_opt (fun case -> Tests_case.case_id ~suite:owner case = id) suite.cases))
                              else None)
                            suites
                        with
                        | Some (suite, None) -> Ok ((suite, Tests_case.Everything) :: picked)
                        | Some (suite, Some (Some case)) -> Ok ((suite, Tests_case.Cases (case, [])) :: picked)
                        | Some (_, Some None) | None -> Error (`Tests (Unknown_test id))))
                  (Ok []) ids
              in
              let by_path =
                Option.fold ~none:[]
                  ~some:(fun path ->
                    List.filter_map
                      (fun (suite : Tests_case.suite) ->
                        if Tests_project.under path suite.dir then Some (suite, Tests_case.Everything)
                        else
                          match List.filter (fun (case : Tests_case.case) -> Option.fold ~none:false ~some:(Tests_project.under path) case.file) suite.cases with
                          | [] -> None
                          | case :: more -> Some (suite, Tests_case.Cases (case, more)))
                      suites)
                  path
              in
              let selection =
                Result.bind by_id (fun by_id ->
                    let wanted =
                      match (ids, path) with [], None -> List.map (fun suite -> (suite, Tests_case.Everything)) suites | _ -> List.rev by_id @ by_path
                    in
                    let merged =
                      List.fold_left
                        (fun merged ((suite : Tests_case.suite), pick) ->
                          let id = Tests_case.suite_id suite in
                          match (List.assoc_opt id merged, pick) with
                          | None, _ -> merged @ [ (id, (suite, pick)) ]
                          | Some (_, Tests_case.Everything), _ -> merged
                          | Some _, Tests_case.Everything -> List.map (fun (key, value) -> (key, if key = id then (suite, pick) else value)) merged
                          | Some (_, Cases (first, more)), Cases (case, others) ->
                              let all = first :: more in
                              let fresh = List.filter (fun case -> not (List.mem case all)) (case :: others) in
                              List.map (fun (key, value) -> (key, if key = id then (suite, Tests_case.Cases (first, more @ fresh)) else value)) merged)
                        [] wanted
                    in
                    match merged with [] -> Error (`Tests (Nothing_to_run (Option.value ~default:"." path))) | _ -> Ok (List.map snd merged))
              in
              let watch = Derived.Flag.fold ~on:Tests_case.Watching ~off:Tests_case.Once asked.watch in
              let coverage = Derived.Flag.fold ~on:Tests_case.Covered ~off:Tests_case.Uncovered asked.coverage in
              Result.map_error failure
                (Result.bind selection (fun selection ->
                     match (watch, selection) with
                     | Watching, ([] | _ :: _ :: _) -> Error (`Tests (Watch_needs_one_suite (List.length selection)))
                     | (Once | Watching), _ ->
                         let id =
                           Mutex.protect lock (fun () ->
                               Printf.sprintf "r%d"
                                 (1
                                 + List.fold_left
                                     (fun most (id, _) -> max most (Option.value ~default:0 (Option.bind (Tests_text.after ~prefix:"r" id) int_of_string_opt)))
                                     0 !entries))
                         in
                         let jobs =
                           List.fold_left
                             (fun jobs (index, ((suite : Tests_case.suite), pick)) ->
                               Result.bind jobs (fun jobs ->
                                   let reports = List.fold_left Filename.concat store [ id; string_of_int index ] in
                                   let pick = Tests_adapter.narrowed suite pick in
                                   Result.map
                                     (fun command -> jobs @ [ { project; suite; pick; command; reports; stage = Waiting; since = 0.; heard = [] } ])
                                     (Result.map_error
                                        (fun `Watch_unsupported -> `Tests (Watch_unsupported (Tests_case.suite_id suite)))
                                        (Tests_adapter.command project suite pick ~reports watch coverage))))
                             (Ok []) (List.mapi (fun index picked -> (index + 1, picked)) selection)
                         in
                         Result.map
                           (fun jobs ->
                             List.iter (fun (job : job) -> ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; job.reports ]))) jobs;
                             let run = { id; started = Unix.gettimeofday (); watch; jobs; halt = Go } in
                             Mutex.protect lock (fun () -> entries := (id, Live run) :: !entries);
                             ignore (Thread.create execute run);
                             ({ run = id; state = (match watch with Once -> Running | Watching -> Watching); suites = List.map (fun (job : job) -> Tests_case.suite_id job.suite) jobs }
                               : started))
                           jobs)));
          Tool.typed ~name:"tests_runs" ~answer:runs_jsonschema
            ~about:
              "Recent test runs, newest first (up to 50, kept across restarts): state (running, watching, passed, failed, errored, stopped), the \
               passed, failed and skipped counts, done of total, and duration. Trends over time come from here."
            Reads Derived.nothing runs_to_json (fun () ->
              Ok
                {
                  runs =
                    List.map
                      (fun (snapshot : snapshot) ->
                        {
                          id = snapshot.run;
                          state = snapshot.state;
                          started_at = stamp snapshot.started;
                          duration_ms = snapshot.ms;
                          passed = counted snapshot passed;
                          failed = counted snapshot failed;
                          skipped = counted snapshot skipped;
                          finished = snapshot.finished;
                          total = snapshot.total;
                          suites = List.length snapshot.suites;
                        })
                      (snapshots ());
                });
          Tool.typed ~name:"tests_results"
            ~about:
              "One run's results, live while it runs: state, passed/failed/skipped, done of total (for a progress bar), duration, and every test's \
               status, duration, failure message, expected and actual values when the assertion compared two, and file and line. errors lists suites \
               that ended without any result (a build error, a missing tool) with their last output. run is a run id or \"latest\". Shape: \
               {run, state, startedAt, durationMs, passed, failed, skipped, done, total?, results: [{id, name, suite, status, durationMs?, \
               message?, expected?, actual?, path?, line?}], errors?: [{suite, code, exitCode?, output?}]}."
            Reads { schema = named_jsonschema; of_json = named_of_json } results_to_json (fun ({ run } : named) ->
              Result.map_error failure
                (Result.map
                   (fun (_, (snapshot : snapshot)) ->
                     {
                       run = snapshot.run;
                       state = snapshot.state;
                       started_at = stamp snapshot.started;
                       duration_ms = snapshot.ms;
                       passed = counted snapshot passed;
                       failed = counted snapshot failed;
                       skipped = counted snapshot skipped;
                       finished = snapshot.finished;
                       total = snapshot.total;
                       results =
                         List.map
                           (fun (suite, (outcome : Tests_case.outcome)) ->
                             let status, message, comparison =
                               match outcome.verdict with
                               | Passed -> (Tests_case.Kept.Passed, None, None)
                               | Skipped -> (Tests_case.Kept.Skipped, None, None)
                               | Failed { message; comparison } -> (Tests_case.Kept.Failed, Some message, comparison)
                             in
                             {
                               id = Tests_case.case_id ~suite outcome.case;
                               name = Tests_case.name outcome.case;
                               suite;
                               status;
                               duration_ms = outcome.ms;
                               message;
                               expected = Option.map (fun (compared : Tests_case.comparison) -> compared.expected) comparison;
                               actual = Option.map (fun (compared : Tests_case.comparison) -> compared.actual) comparison;
                               path = outcome.case.file;
                               line = outcome.case.line;
                             })
                           snapshot.outcomes;
                       errors = (match snapshot.breakages with [] -> None | broke -> Some (List.map broken broke));
                     })
                   (found run)));
          Tool.typed ~name:"tests_stop"
            ~about:"Stop a running or watching test run: its current process group gets SIGTERM, then SIGKILL; suites not started yet are skipped."
            Changes { schema = wanted_jsonschema; of_json = wanted_of_json } stopped_to_json (fun ({ run } : wanted) ->
              Result.map_error failure
                (Result.bind (found run) (fun (live, (snapshot : snapshot)) ->
                     match (live, snapshot.state) with
                     | Some run, (Running | Watching) ->
                         let going =
                           Mutex.protect lock (fun () ->
                               run.halt <- Halt;
                               List.filter_map (fun (job : job) -> match job.stage with Going process -> Some process | Waiting | Done _ | Broke _ | Cancelled -> None) run.jobs)
                         in
                         List.iter (fun process -> ignore (Terminal.Process.stop process)) going;
                         Ok ({ run = run.id; state = Stopped } : stopped)
                     | _ -> Error (`Tests (Not_running snapshot.run)))));
          Tool.typed ~name:"tests_coverage"
            ~about:
              "Coverage a finished run measured, in percent per file and in total: lines, statements, functions, branches. Only for runs started with \
               coverage on, by Vitest with @vitest/coverage-v8 or -istanbul, or Jest."
            Reads { schema = wanted_jsonschema; of_json = wanted_of_json } measured_to_json (fun ({ run } : wanted) ->
              Result.map_error failure
                (Result.bind (found run) (fun (_, (snapshot : snapshot)) ->
                     Option.to_result ~none:(`Tests (No_coverage snapshot.run))
                       (Option.map (fun ({ total; files } : coverage) -> { run = snapshot.run; total; files }) snapshot.coverage))));
        ] );
  ]
