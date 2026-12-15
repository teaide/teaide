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
type state = Running | Watching | Passed | Failed | Errored | Stopped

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
  coverage : Yojson.Safe.t option;
}

(** A run the server knows: still going, or kept after it ended. *)
type entry = Live of run | Kept of snapshot

let servers : (string * (unit -> By_fields.t list)) list =
  [
    ( "tests",
      fun () ->
        let root = Sys.getcwd () in
        let store = List.fold_left Filename.concat root [ ".teaide"; "tests"; "runs" ] in
        let lock = Mutex.create () in
        let capacity = 50000 and kept = 50 in
        let failure = function
          | `Tool (failure : Tool.failure) -> failure
          | `Tests (Unknown_run run) -> Tool.unknown "run" (`String run)
          | `Tests (Unknown_test id) -> Tool.unknown "test" (`String id)
          | `Tests (Nothing_to_run path) -> { Tool.code = "nothing_to_run"; id = `String path; text = "No tests under " ^ path }
          | `Tests (Watch_unsupported suite) -> { Tool.code = "watch_unsupported"; id = `String suite; text = "Cannot watch " ^ suite }
          | `Tests (Watch_needs_one_suite count) -> { Tool.code = "watch_needs_one_suite"; id = `Int count; text = "Watch one suite at a time" }
          | `Tests (Not_running run) -> { Tool.code = "not_running"; id = `String run; text = "Not running: " ^ run }
          | `Tests (No_coverage run) -> { Tool.code = "no_coverage"; id = `String run; text = "No coverage for " ^ run }
        in
        let stamp time =
          let at = Unix.gmtime time in
          `String (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec)
        in
        let states = [ ("running", Running); ("watching", Watching); ("passed", Passed); ("failed", Failed); ("errored", Errored); ("stopped", Stopped) ] in
        let state_name state = fst (List.find (fun (_, known) -> known = state) states) in
        let breakage_to_json suite = function
          | Silent { exit; output } ->
              `Assoc [ ("suite", `String suite); ("code", `String "no_results"); ("exitCode", `Int exit); ("output", `List (List.map (fun line -> `String line) output)) ]
          | Unstartable text -> `Assoc [ ("suite", `String suite); ("code", `String "unstartable"); ("error", `String text) ]
        in
        let persist snapshot =
          let rec made dir = if not (Sys.file_exists dir) then (made (Filename.dirname dir); try Sys.mkdir dir 0o755 with Sys_error _ -> ()) in
          made store;
          let path = Filename.concat store (snapshot.run ^ ".json") in
          try
            Yojson.Safe.to_file (path ^ ".part")
              (`Assoc
                ([
                   ("run", `String snapshot.run);
                   ("started", `Float snapshot.started);
                   ("ms", `Int snapshot.ms);
                   ("state", `String (state_name snapshot.state));
                   ("suites", `List (List.map (fun suite -> `String suite) snapshot.suites));
                   ( "outcomes",
                     `List (List.map (fun (suite, outcome) -> `Assoc [ ("suite", `String suite); ("outcome", Tests_case.outcome_to_json outcome) ]) snapshot.outcomes) );
                   ("breakages", `List (List.map (fun (suite, breakage) -> breakage_to_json suite breakage) snapshot.breakages));
                   ("finished", `Int snapshot.finished);
                 ]
                @ Option.fold ~none:[] ~some:(fun total -> [ ("total", `Int total) ]) snapshot.total
                @ Option.fold ~none:[] ~some:(fun coverage -> [ ("coverage", coverage) ]) snapshot.coverage));
            Sys.rename (path ^ ".part") path
          with Sys_error _ -> ()
        in
        let entries =
          let restored json =
            let open Yojson.Safe.Util in
            let listed key = Option.value ~default:[] (to_option to_list (member key json)) in
            Option.bind (to_string_option (member "run" json)) (fun run ->
                Option.map
                  (fun state ->
                    {
                      run;
                      started = Option.value ~default:0. (to_number_option (member "started" json));
                      ms = Option.value ~default:0 (to_int_option (member "ms" json));
                      state = (match state with Running | Watching -> Stopped | Passed | Failed | Errored | Stopped -> state);
                      suites = List.filter_map to_string_option (listed "suites");
                      outcomes =
                        List.filter_map
                          (fun item ->
                            Option.bind (to_string_option (member "suite" item)) (fun suite ->
                                Option.map (fun outcome -> (suite, outcome)) (Tests_case.outcome_of_json (member "outcome" item))))
                          (listed "outcomes");
                      breakages =
                        List.filter_map
                          (fun item ->
                            Option.bind (to_string_option (member "suite" item)) (fun suite ->
                                match to_string_option (member "code" item) with
                                | Some "no_results" ->
                                    Some
                                      ( suite,
                                        Silent
                                          {
                                            exit = Option.value ~default:0 (to_int_option (member "exitCode" item));
                                            output = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "output" item)));
                                          } )
                                | Some "unstartable" -> Some (suite, Unstartable (Option.value ~default:"" (to_string_option (member "error" item))))
                                | Some _ | None -> None))
                          (listed "breakages");
                      finished = Option.value ~default:0 (to_int_option (member "finished" json));
                      total = to_int_option (member "total" json);
                      coverage = (match member "coverage" json with `Null -> None | coverage -> Some coverage);
                    })
                  (List.assoc_opt (Option.value ~default:"" (to_string_option (member "state" json))) states))
          in
          ref
            (List.map
               (fun snapshot -> (snapshot.run, Kept snapshot))
               (List.sort
                  (fun (a : snapshot) (b : snapshot) -> compare b.started a.started)
                  (List.filter_map
                     (fun name ->
                       match Filename.check_suffix name ".json" with
                       | false -> None
                       | true -> ( match Yojson.Safe.from_file (Filename.concat store name) with exception (Yojson.Json_error _ | Sys_error _) -> None | json -> restored json))
                     (match Sys.readdir store with exception Sys_error _ -> [] | names -> Array.to_list names))))
        in
        let heard job fresh =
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
        let observed run =
          let seen =
            List.map
              (fun job ->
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
          let going = List.exists (fun job -> match job.stage with Waiting | Going _ -> true | Done _ | Broke _ | Cancelled -> false) run.jobs in
          let sizes = List.map (fun job -> match job.pick with Everything -> List.length job.suite.cases | Cases (_, more) -> 1 + List.length more) run.jobs in
          {
            run = run.id;
            started = run.started;
            ms = int_of_float ((Unix.gettimeofday () -. run.started) *. 1000.);
            state =
              (match (run.halt, going, run.watch) with
              | Halt, _, _ -> Stopped
              | Go, true, Once -> Running
              | Go, true, Watching -> Watching
              | Go, false, _ when List.exists (fun (_, outcome) -> failing outcome) outcomes -> Failed
              | Go, false, _ when breakages <> [] -> Errored
              | Go, false, _ -> Passed);
            suites = List.map (fun job -> Tests_case.suite_id job.suite) run.jobs;
            outcomes;
            breakages;
            finished = List.fold_left (fun sum (_, _, _, count) -> sum + count) 0 seen;
            total = (if List.mem 0 sizes then None else Some (List.fold_left ( + ) 0 sizes));
            coverage = None;
          }
        in
        let measured run =
          let open Yojson.Safe.Util in
          let summaries =
            List.filter_map
              (fun job ->
                match Yojson.Safe.from_file (List.fold_left Filename.concat job.reports [ "coverage"; "coverage-summary.json" ]) with
                | exception (Yojson.Json_error _ | Sys_error _) -> None
                | json -> Some (job, json))
              run.jobs
          in
          let metrics = [ "lines"; "statements"; "functions"; "branches" ] in
          let percent covered total = if total = 0 then 100. else Float.round (float_of_int covered *. 10000. /. float_of_int total) /. 100. in
          let counted json metric key = Option.value ~default:0 (to_int_option (member key (member metric json))) in
          match summaries with
          | [] -> None
          | _ ->
              Some
                (`Assoc
                  [
                    ( "total",
                      `Assoc
                        (List.concat_map
                           (fun metric ->
                             let covered = List.fold_left (fun sum (_, json) -> sum + counted (member "total" json) metric "covered") 0 summaries in
                             let total = List.fold_left (fun sum (_, json) -> sum + counted (member "total" json) metric "total") 0 summaries in
                             [ (metric, `Float (percent covered total)) ]
                             @ if metric = "lines" then [ ("coveredLines", `Int covered); ("totalLines", `Int total) ] else [])
                           metrics) );
                    ( "files",
                      `List
                        (List.concat_map
                           (fun (job, json) ->
                             List.filter_map
                               (fun (path, file) ->
                                 match path with
                                 | "total" -> None
                                 | _ ->
                                     Some
                                       (`Assoc
                                         (("path", `String (Tests_project.of_absolute job.project path))
                                         :: List.map (fun metric -> (metric, `Float (percent (counted file metric "covered") (counted file metric "total")))) metrics)))
                               (match json with `Assoc fields -> fields | _ -> []))
                           summaries) );
                  ])
        in
        let execute run =
          List.iter
            (fun job ->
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
                       (fun snapshot ->
                         match List.filter_map (fun (owner, (outcome : Tests_case.outcome)) -> if owner = id then Some outcome.case else None) snapshot.outcomes with
                         | [] -> None
                         | cases -> Some cases)
                       earlier)
                in
                { suite with cases = suite.cases @ List.filter (fun case -> not (List.mem (Tests_case.case_id ~suite:id case) known)) previous })
              (Tests_adapter.discover project) )
        in
        let found arguments =
          Result.bind (By_fields.argument arguments "run") (fun wanted ->
              Mutex.protect lock (fun () ->
                  let entry = match wanted with "latest" -> List.nth_opt !entries 0 | _ -> Option.map (fun entry -> (wanted, entry)) (List.assoc_opt wanted !entries) in
                  Option.to_result ~none:(`Tests (Unknown_run wanted))
                    (Option.map (fun (_, entry) -> match entry with Live run -> (Some run, observed run) | Kept snapshot -> (None, snapshot)) entry)))
        in
        let numbers snapshot =
          let count wanted = List.length (List.filter (fun (_, (outcome : Tests_case.outcome)) -> wanted outcome.verdict) snapshot.outcomes) in
          [
            ("state", `String (state_name snapshot.state));
            ("startedAt", stamp snapshot.started);
            ("durationMs", `Int snapshot.ms);
            ("passed", `Int (count (function Passed -> true | Skipped | Failed _ -> false)));
            ("failed", `Int (count (function Failed _ -> true | Passed | Skipped -> false)));
            ("skipped", `Int (count (function Skipped -> true | Passed | Failed _ -> false)));
            ("done", `Int snapshot.finished);
          ]
          @ Option.fold ~none:[] ~some:(fun total -> [ ("total", `Int total) ]) snapshot.total
        in
        [
          {
            By_fields.name = "tests_discover";
            about =
              "The project's tests, found without running them: dune test stanzas and inline tests (ppx_inline_test, ppx_expect), Vitest, Jest, \
               Playwright, pytest, and Gradle or Maven through their JUnit XML. Each suite lists its tests with file and line; tests only a run can \
               name (a dune test's ok/FAIL lines, Alcotest cases) appear once the suite has run. Pass suite or test ids to tests_run.";
            access = Tool.Reads;
            fields = [];
            run =
              (fun _ ->
                let _, suites = discovered () in
                Ok
                  (`Assoc
                    [
                      ( "suites",
                        `List
                          (List.map
                             (fun (suite : Tests_case.suite) ->
                               let id = Tests_case.suite_id suite in
                               `Assoc
                                 [
                                   ("id", `String id);
                                   ("framework", `String (Tests_case.framework suite.runner));
                                   ("path", `String suite.dir);
                                   ( "tests",
                                     `List
                                       (List.map
                                          (fun (case : Tests_case.case) ->
                                            `Assoc
                                              ([ ("id", `String (Tests_case.case_id ~suite:id case)); ("name", `String (Tests_case.name case)) ]
                                              @ Option.fold ~none:[] ~some:(fun file -> [ ("path", `String file) ]) case.file
                                              @ Option.fold ~none:[] ~some:(fun line -> [ ("line", `Int line) ]) case.line))
                                          suite.cases) );
                                 ])
                             suites) );
                    ]));
          };
          {
            name = "tests_run";
            about =
              "Run tests in the background and answer at once with the run id. Without arguments it runs every suite; ids (suite or test ids from \
               tests_discover or tests_results) or path (a folder or file) narrow it. To rerun failures, pass the ids of the failed results. watch keeps \
               one suite running and rerunning on changes (dune tests and Vitest); coverage asks Vitest (with a coverage provider) or Jest for coverage. \
               Follow the run with tests_results {run}, stop it with tests_stop.";
            access = Tool.Changes;
            fields =
              [
                By_fields.optional "ids" `Strings "Suite or test ids to run";
                By_fields.optional "path" `String "Run the suites and tests under this folder or file";
                By_fields.optional "watch" `Boolean "Keep running and rerun on changes";
                By_fields.optional "coverage" `Boolean "Measure coverage";
              ];
            run =
              (fun arguments ->
                let open Yojson.Safe.Util in
                let ids = match member "ids" arguments with `List items -> List.filter_map to_string_option items | `String id -> [ id ] | _ -> [] in
                let path =
                  Option.map
                    (fun path ->
                      let path = if Filename.is_relative path then path else Option.value ~default:path (Tests_text.after ~prefix:(root ^ "/") path) in
                      let path = Option.value ~default:path (Tests_text.after ~prefix:"./" path) in
                      if String.length path > 1 && String.ends_with ~suffix:"/" path then String.sub path 0 (String.length path - 1) else path)
                    (match to_string_option (member "path" arguments) with Some "" -> None | given -> given)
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
                let watch = By_fields.flag arguments "watch" ~set:Tests_case.Watching ~unset:Tests_case.Once in
                let coverage = By_fields.flag arguments "coverage" ~set:Tests_case.Covered ~unset:Tests_case.Uncovered in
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
                               List.iter (fun job -> ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; job.reports ]))) jobs;
                               let run = { id; started = Unix.gettimeofday (); watch; jobs; halt = Go } in
                               Mutex.protect lock (fun () -> entries := (id, Live run) :: !entries);
                               ignore (Thread.create execute run);
                               `Assoc
                                 [
                                   ("run", `String id);
                                   ("state", `String (state_name (match watch with Once -> Running | Watching -> Watching)));
                                   ("suites", `List (List.map (fun job -> `String (Tests_case.suite_id job.suite)) jobs));
                                 ])
                             jobs)));
          };
          {
            name = "tests_runs";
            about =
              "Recent test runs, newest first (up to 50, kept across restarts): state (running, watching, passed, failed, errored, stopped), the \
               passed, failed and skipped counts, done of total, and duration. Trends over time come from here.";
            access = Tool.Reads;
            fields = [];
            run =
              (fun _ ->
                Ok (`Assoc [ ("runs", `List (List.map (fun snapshot -> `Assoc ((("id", `String snapshot.run) :: numbers snapshot) @ [ ("suites", `Int (List.length snapshot.suites)) ])) (snapshots ()))) ]));
          };
          {
            name = "tests_results";
            about =
              "One run's results, live while it runs: state, passed/failed/skipped, done of total (for a progress bar), duration, and every test's \
               status, duration, failure message, expected and actual values when the assertion compared two, and file and line. errors lists suites \
               that ended without any result (a build error, a missing tool) with their last output. run is a run id or \"latest\". Shape: \
               {run, state, startedAt, durationMs, passed, failed, skipped, done, total?, results: [{id, name, suite, status, durationMs?, \
               message?, expected?, actual?, path?, line?}], errors?: [{suite, code, exitCode?, output?}]}.";
            access = Tool.Reads;
            fields = [ By_fields.required "run" `String "A run id from tests_run or tests_runs, or \"latest\"" ];
            run =
              (fun arguments ->
                Result.map_error failure
                  (Result.map
                     (fun (_, snapshot) ->
                       `Assoc
                         ((("run", `String snapshot.run) :: numbers snapshot)
                         @ [
                             ( "results",
                               `List
                                 (List.map
                                    (fun (suite, (outcome : Tests_case.outcome)) ->
                                      `Assoc
                                        ([
                                           ("id", `String (Tests_case.case_id ~suite outcome.case));
                                           ("name", `String (Tests_case.name outcome.case));
                                           ("suite", `String suite);
                                           ( "status",
                                             `String (match outcome.verdict with Passed -> "passed" | Failed _ -> "failed" | Skipped -> "skipped") );
                                         ]
                                        @ Option.fold ~none:[] ~some:(fun ms -> [ ("durationMs", `Int ms) ]) outcome.ms
                                        @ (match outcome.verdict with
                                          | Passed | Skipped -> []
                                          | Failed { message; comparison } ->
                                              [ ("message", `String message) ]
                                              @ Option.fold ~none:[]
                                                  ~some:(fun (compared : Tests_case.comparison) ->
                                                    [ ("expected", `String compared.expected); ("actual", `String compared.actual) ])
                                                  comparison)
                                        @ Option.fold ~none:[] ~some:(fun file -> [ ("path", `String file) ]) outcome.case.file
                                        @ Option.fold ~none:[] ~some:(fun line -> [ ("line", `Int line) ]) outcome.case.line))
                                    snapshot.outcomes) );
                           ]
                         @ match snapshot.breakages with [] -> [] | broken -> [ ("errors", `List (List.map (fun (suite, breakage) -> breakage_to_json suite breakage) broken)) ]))
                     (found arguments)));
          };
          {
            name = "tests_stop";
            about = "Stop a running or watching test run: its current process group gets SIGTERM, then SIGKILL; suites not started yet are skipped.";
            access = Tool.Changes;
            fields = [ By_fields.required "run" `String "The run id, or \"latest\"" ];
            run =
              (fun arguments ->
                Result.map_error failure
                  (Result.bind (found arguments) (fun (live, snapshot) ->
                       match (live, snapshot.state) with
                       | Some run, (Running | Watching) ->
                           let going =
                             Mutex.protect lock (fun () ->
                                 run.halt <- Halt;
                                 List.filter_map (fun job -> match job.stage with Going process -> Some process | Waiting | Done _ | Broke _ | Cancelled -> None) run.jobs)
                           in
                           List.iter (fun process -> ignore (Terminal.Process.stop process)) going;
                           Ok (`Assoc [ ("run", `String run.id); ("state", `String (state_name Stopped)) ])
                       | _ -> Error (`Tests (Not_running snapshot.run)))));
          };
          {
            name = "tests_coverage";
            about =
              "Coverage a finished run measured, in percent per file and in total: lines, statements, functions, branches. Only for runs started with \
               coverage on, by Vitest with @vitest/coverage-v8 or -istanbul, or Jest.";
            access = Tool.Reads;
            fields = [ By_fields.required "run" `String "The run id, or \"latest\"" ];
            run =
              (fun arguments ->
                Result.map_error failure
                  (Result.bind (found arguments) (fun (_, snapshot) ->
                       Option.to_result ~none:(`Tests (No_coverage snapshot.run))
                         (Option.map
                            (fun coverage -> match coverage with `Assoc fields -> `Assoc (("run", `String snapshot.run) :: fields) | other -> other)
                            snapshot.coverage))));
          };
        ]
    );
  ]
