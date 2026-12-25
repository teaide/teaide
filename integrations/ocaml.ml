open Jsonkit.Primitives

(** Why an ocaml call failed. *)
type error =
  | Unstartable of { program : string; report : string }  (** The program is missing or the system refused to start it. *)
  | Refused of { program : string; status : int; output : string }  (** It ran and failed. *)
  | No_dune_project  (** Neither the project nor a folder in it has a dune-project, so there is nothing for dune. *)

(** A dune build that finished: when, how long it took, how it ended, and what it printed. *)
type outcome = { finished : float; seconds : float; ending : [ `Passed | `Failed ]; problems : Ocaml_output.problem list; output : string }

(** The project's latest build, with the newest source change it saw when it began. *)
type build =
  | Never
  | Running of { stamp : float; last : outcome option }
  | Built of { stamp : float; outcome : outcome }

(** Where a build stands. *)
type phase = Building [@name "building"] | Passed [@name "passed"] | Failed [@name "failed"] [@@deriving to_json, jsonschema] [@@compact_variants]

(** A build as a client reads it; one that has not ended yet has no time and no output. *)
type built = {
  state : phase;
  seconds : float option; [@option] [@drop_default]
  finished : float option; [@option] [@drop_default]
  problems : Ocaml_output.problem list;
  output : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

(** A program that could not start, and why. *)
type unstartable = { program : string; report : string } [@@deriving to_json]

(** A program that ran and failed. *)
type refused = { program : string; status : int; output : string } [@@deriving to_json]

(** The code of a toolchain's fault. *)
type coded = { code : string } [@@deriving of_json]

(** Whether the switch holds the project's libraries. *)
type ready = Ready [@name "ready"] | Unchecked [@name "unchecked"] | Missing [@name "missing"] [@@deriving to_json, jsonschema] [@@compact_variants]

type readiness = {
  state : ready;
  switch : string option; [@option] [@drop_default]
  missing : string list option; [@option] [@drop_default]
  fix : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

(** Whether a tool is on the toolchain's path. *)
type present = Found [@name "found"] | Absent [@name "missing"] [@@deriving to_json, jsonschema] [@@compact_variants]

type tool = { name : string; state : present; version : string option; [@option] [@drop_default] path : string option [@option] [@drop_default] }
[@@deriving to_json, jsonschema]

(** The project's toolchain. *)
type toolchain = { source : Toolchain.source; readiness : readiness; prefix : string option; tools : tool list } [@@deriving to_json, jsonschema]

(** The targets to build. *)
type targets = { targets : string option [@option] [@description "Targets separated by spaces, e.g. @check or example/3-router/router.exe"] }
[@@deriving of_json, jsonschema]

type units = { units : Ocaml_output.described list } [@@deriving to_json, jsonschema]

(** A file to promote. *)
type promoting = { path : string option [@option] [@description "A file to promote; all files by default"] } [@@deriving of_json, jsonschema]

type promoted = { promoted : string list } [@@deriving to_json]

(** An installed package. *)
type package = { name : string; version : string; latest : string; scope : Ocaml_output.scope } [@@deriving to_json, jsonschema]

type packages = { switch : string option; packages : package list } [@@deriving to_json, jsonschema]

(** How many packages have a licence of one family. *)
type family = { family : Ocaml_output.family; count : int } [@@deriving to_json, jsonschema]

(** A package's licences. *)
type licensed = { name : string; version : string; licenses : string list; family : Ocaml_output.family } [@@deriving to_json, jsonschema]

type licenses = { families : family list; packages : licensed list } [@@deriving to_json, jsonschema]

let run program arguments =
  let reading, writing = Unix.pipe ~cloexec:true () in
  match Unix.create_process program (Array.of_list (program :: arguments)) Unix.stdin writing writing with
  | exception Unix.Unix_error (error, _, _) ->
      Unix.close reading;
      Unix.close writing;
      Error (`Ocaml (Unstartable { program; report = Unix.error_message error }))
  | pid ->
      Unix.close writing;
      let channel = Unix.in_channel_of_descr reading in
      let output = In_channel.input_all channel in
      close_in channel;
      let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
      Ok (Exit_status.code (Exit_status.of_unix (reap ())), output)

let located program =
  List.find_map
    (fun directory ->
      let path = Filename.concat directory program in
      match Unix.access path [ Unix.X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None)
    (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))

let failure = function
  | (`Tool _ | `Files _) as wrong -> Files.failure wrong
  | `Toolchain error ->
      let described = Toolchain.json_of_error error in
      {
        Tool.code = Result.fold ~ok:(fun ({ code } : coded) -> code) ~error:(fun (`Derived _) -> "toolchain") (Derived.read coded_of_json described);
        id = Tool.Described (Yojson.Safe.to_basic described);
        text = "The project's toolchain: " ^ Yojson.Safe.to_string described;
      }
  | `Ocaml (Unstartable { program; report }) ->
      { Tool.code = "unstartable"; id = Tool.Described (unstartable_to_json { program; report }); text = Printf.sprintf "Cannot start %s: %s" program report }
  | `Ocaml (Refused { program; status; output }) ->
      { Tool.code = "refused"; id = Tool.Described (refused_to_json { program; status; output }); text = Printf.sprintf "%s exited with %d: %s" program status output }
  | `Ocaml No_dune_project ->
      { Tool.code = "no_dune_project"; id = Tool.Nothing; text = "Not an OCaml project: no dune-project here or in a folder of it, so dune does not run." }

let ocaml () =
  let root = Sys.getcwd () in
  let lock = Mutex.create () in
  let state = ref Never in
  let latest = ref None in
  let project () =
    let skipped name = name = "" || name.[0] = '.' || name.[0] = '_' || name = "node_modules" in
    let rec found depth = function
      | [] -> None
      | _ when depth > 3 -> None
      | folders -> (
          match List.find_opt (fun folder -> Sys.file_exists (Filename.concat (Filename.concat root folder) "dune-project")) folders with
          | Some folder -> Some folder
          | None ->
              found (depth + 1)
                (List.concat_map
                   (fun folder ->
                     match Sys.readdir (Filename.concat root folder) with
                     | exception Sys_error _ -> []
                     | names ->
                         List.filter_map
                           (fun name ->
                             let path = if folder = "" then name else Filename.concat folder name in
                             if (not (skipped name)) && Sys.is_directory (Filename.concat root path) then Some path else None)
                           (List.sort compare (Array.to_list names)))
                   folders))
    in
    Option.to_result ~none:(`Ocaml No_dune_project) (found 0 [ "" ])
  in
  let dune folder arguments =
    let program, arguments = Toolchain.wrapped ~root "dune" (arguments @ [ "--root"; (match folder with "" -> "." | folder -> folder) ]) in
    run program arguments
  in
  let placed folder path = match folder with "" -> path | folder -> Filename.concat folder path in
  let newest folder =
    let rec walk dir newest =
      match Sys.readdir dir with
      | exception Sys_error _ -> newest
      | names ->
          Array.fold_left
            (fun newest name ->
              let path = Filename.concat dir name in
              if name = "" || name.[0] = '.' || name.[0] = '_' || name = "node_modules" then newest
              else
                match Unix.stat path with
                | exception Unix.Unix_error _ -> newest
                | { st_kind = S_DIR; _ } -> walk path newest
                | { st_kind = S_REG; st_mtime; _ }
                  when List.exists (Filename.check_suffix name) [ ".ml"; ".mli"; ".mll"; ".mly"; ".re"; ".rei"; ".eml"; ".opam" ]
                       || List.mem name [ "dune"; "dune-project" ] ->
                    Float.max newest st_mtime
                | _ -> newest)
            newest names
    in
    walk (Filename.concat root folder) 0.
  in
  let tail text = if String.length text > 6000 then String.sub text (String.length text - 6000) 6000 else text in
  let build folder targets =
    let started = Unix.gettimeofday () in
    Result.map
      (fun (status, output) ->
        {
          finished = Unix.gettimeofday ();
          seconds = Unix.gettimeofday () -. started;
          ending = (if status = 0 then `Passed else `Failed);
          problems =
            List.map
              (fun (problem : Ocaml_output.problem) ->
                let problem = { problem with path = placed folder problem.path } in
                match In_channel.with_open_bin (Filename.concat root problem.path) In_channel.input_all with
                | text -> Ocaml_output.in_characters text problem
                | exception Sys_error _ -> problem)
              (Ocaml_output.problems output);
          output = tail output;
        })
      (dune folder ([ "build"; "--display=quiet" ] @ targets))
  in
  let unlocked (outcome : outcome) =
    match Str.search_forward (Str.regexp "locked the build directory\\|Another Dune instance is currently running") outcome.output 0 with
    | _ -> None
    | exception Not_found -> Some outcome
  in
  let described (outcome : outcome) state =
    {
      state;
      seconds = Some (Float.round (outcome.seconds *. 100.) /. 100.);
      finished = Some outcome.finished;
      problems = outcome.problems;
      output = Some (match (outcome.ending, outcome.problems) with `Failed, [] -> outcome.output | _ -> "");
    }
  in
  let building = { state = Building; seconds = None; finished = None; problems = []; output = None } in
  let ended outcome = match outcome.ending with `Passed -> Passed | `Failed -> Failed in
  let watched folder =
    let seen = newest folder in
    let start last =
      state := Running { stamp = seen; last };
      ignore
        (Thread.create
           (fun () ->
             let finished = build folder [ "@check" ] in
             Mutex.protect lock (fun () ->
                 state :=
                   match (Option.bind (Result.to_option finished) unlocked, finished, last) with
                   | Some outcome, _, _ -> Built { stamp = seen; outcome }
                   | None, Ok _, Some earlier -> Built { stamp = 0.; outcome = earlier }
                   | None, Error _, Some earlier -> Built { stamp = seen; outcome = earlier }
                   | None, _, None -> Never))
           ())
    in
    Mutex.protect lock (fun () ->
        match !state with
        | Never ->
            start None;
            building
        | Running { last = Some outcome; _ } -> described outcome Building
        | Running { last = None; _ } -> building
        | Built { stamp; outcome } when seen > stamp ->
            start (Some outcome);
            described outcome Building
        | Built { outcome; _ } -> described outcome (ended outcome))
  in
  let packages () =
    let opam = Option.value ~default:"opam" (located "opam") in
    let listed arguments =
      Result.bind (run opam (arguments @ [ "--short"; "--color=never" ])) (fun (status, output) ->
          if status <> 0 then Error (`Ocaml (Refused { program = "opam"; status; output = tail output }))
          else
            Ok
              (List.filter_map
                 (fun line -> match List.filter (fun word -> word <> "") (String.split_on_char ' ' line) with [ name; version ] -> Some (name, version) | _ -> None)
                 (String.split_on_char '\n' output)))
    in
    Result.bind (listed [ "list"; "--installed"; "--columns=name,installed-version" ]) (fun installed ->
        Result.map
          (fun available ->
            let own =
              List.filter_map
                (fun name -> if Filename.check_suffix name ".opam" then Some (Filename.chop_suffix name ".opam") else None)
                (Array.to_list (try Sys.readdir root with Sys_error _ -> [||]))
            in
            let declared =
              List.concat_map
                (fun name ->
                  match In_channel.with_open_bin (Filename.concat root (name ^ ".opam")) In_channel.input_all with
                  | exception Sys_error _ -> []
                  | text -> Ocaml_output.depends text)
                own
            in
            {
              switch = Sys.getenv_opt "OPAM_SWITCH_PREFIX";
              packages =
                List.map
                  (fun (name, version) ->
                    let scope : Ocaml_output.scope =
                      match List.filter_map (fun (named, scope) -> if named = name then Some scope else None) declared with
                      | [] -> Transitive
                      | scopes when List.mem Ocaml_output.Direct scopes -> Direct
                      | _ -> Test
                    in
                    ({ name; version; latest = Option.value ~default:version (List.assoc_opt name available); scope } : package))
                  (List.filter (fun (name, _) -> not (List.mem name own)) installed);
            })
          (match !latest with
          | Some found -> Ok found
          | None ->
              Result.map
                (fun found ->
                  latest := Some found;
                  found)
                (listed [ "list"; "--available"; "--columns=name,version" ])))
  in
  [
    Tool.typed ~name:"ocaml_toolchain" ~answer:toolchain_jsonschema
      ~about:
        "The project's OCaml toolchain: where it comes from (the opam switch or command prefix .teaide/toolchain.json names, a \
         local _opam, or the environment TeaIDE started in), its folder, whether its switch holds every library the project's \
         dune files use (and how to install the missing ones), and the version of each tool in it (ocaml, dune, ocamllsp, \
         ocamlformat, opam)."
      Reads Derived.nothing toolchain_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun (found : Toolchain.t) ->
               {
                 source = found.source;
                 readiness =
                   (match Toolchain.readiness found root with
                   | Ready -> { state = Ready; switch = None; missing = None; fix = None }
                   | Unchecked -> { state = Unchecked; switch = None; missing = None; fix = None }
                   | Missing { switch; libraries = first, rest } ->
                       { state = Missing; switch = Some switch; missing = Some (first :: rest); fix = Some (Toolchain.remedy ~switch (first :: rest)) });
                 prefix = found.prefix;
                 tools =
                   List.map
                     (fun (name, program, flag) ->
                       Option.fold
                         ~none:{ name; state = Absent; version = None; path = None }
                         ~some:(fun path ->
                           let version =
                             match run path [ flag ] with Ok (0, output) -> String.trim (List.hd (String.split_on_char '\n' output)) | Ok _ | Error _ -> ""
                           in
                           { name; state = Found; version = Some version; path = Some path })
                         (located program))
                     [
                       ("ocaml", "ocamlc", "-version");
                       ("dune", "dune", "--version");
                       ("ocamllsp", "ocamllsp", "--version");
                       ("ocamlformat", "ocamlformat", "--version");
                       ("opam", "opam", "--version");
                     ];
               })
             (Toolchain.detect root)));
    Tool.typed ~name:"ocaml_build" ~answer:built_jsonschema
      ~about:
        "Build with dune now (default target @check, which type-checks everything) and answer how it ended, how long it took and \
         every error, warning and alert with its place."
      Reads { schema = targets_jsonschema; of_json = targets_of_json } built_to_json (fun { targets } ->
        let targets = List.filter (fun word -> word <> "") (String.split_on_char ' ' (Option.value ~default:"@check" targets)) in
        Result.map_error failure
          (Result.bind (project ()) (fun folder ->
               Result.map
                 (fun outcome ->
                   Mutex.protect lock (fun () -> Option.iter (fun outcome -> state := Built { stamp = newest folder; outcome }) (unlocked outcome));
                   described outcome (ended outcome))
                 (build folder (match targets with [] -> [ "@check" ] | given -> given)))));
    Tool.typed ~name:"ocaml_problems" ~answer:built_jsonschema
      ~about:
        "The latest dune build's errors, warnings and alerts; when a source changed since it began, a new @check build starts in \
         the background and state is building until it ends (then passed or failed). Read it repeatedly to watch the build."
      Reads Derived.nothing built_to_json (fun () -> Result.map_error failure (Result.map watched (project ())));
    Tool.typed ~name:"ocaml_describe" ~answer:units_jsonschema
      ~about:
        "The project's libraries and executables from dune describe: each with its folder, modules (and in sources, each module's .ml and .mli) and the libraries it requires; \
         origin is project or installed."
      Reads Derived.nothing units_to_json (fun () ->
        Result.map_error failure
          (Result.bind (project ()) (fun folder ->
               Result.bind (dune folder [ "describe"; "workspace" ]) (fun (status, output) ->
                   if status <> 0 then Error (`Ocaml (Refused { program = "dune"; status; output = tail output })) else Ok { units = Ocaml_output.units output }))));
    Tool.typed ~name:"ocaml_promote"
      ~about:"Accept the outputs the last dune test printed (expect tests, cram) into the sources: dune promote, for one file or all." Changes
      { schema = promoting_jsonschema; of_json = promoting_of_json } promoted_to_json (fun { path } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* paths = Option.fold ~none:(Ok []) ~some:(fun path -> Result.map (fun path -> [ path ]) (Files.inside path)) path in
           let* folder = project () in
           let within path =
             match String.starts_with ~prefix:(folder ^ "/") path with
             | true -> String.sub path (String.length folder + 1) (String.length path - String.length folder - 1)
             | false -> path
           in
           let* status, output = dune folder ("promote" :: List.map within paths) in
           if status <> 0 then Error (`Ocaml (Refused { program = "dune"; status; output = tail output }))
           else Ok { promoted = List.map (fun path -> placed folder path) (Ocaml_output.promoted output) }));
    Tool.typed ~name:"ocaml_packages" ~answer:packages_jsonschema
      ~about:
        "The opam packages installed in the project's switch, each with its version, the newest version opam knows and its scope: \
         direct (the project's .opam files depend on it), test (only for tests or docs) or transitive."
      Reads Derived.nothing packages_to_json (fun () -> Result.map_error failure (packages ()));
    Tool.typed ~name:"ocaml_licenses" ~answer:licenses_jsonschema
      ~about:
        "The licence of every opam package installed in the project's switch, from its opam metadata, with its family: \
         permissive (MIT, ISC, BSD, Apache…), linking exception (LGPL with the OCaml linking exception), weak copyleft (LGPL \
         without it, MPL), strong copyleft (GPL, AGPL) or unknown; a package with several licences takes the most binding. \
         families counts the packages of each. The compiler's virtual base-* packages are left out."
      Reads Derived.nothing licenses_to_json (fun () ->
        let folder = Filename.concat (Option.value ~default:root (Sys.getenv_opt "OPAM_SWITCH_PREFIX")) ".opam-switch/packages" in
        match Sys.readdir folder with
        | exception Sys_error report -> Error { Tool.code = "no_switch"; id = Tool.Named folder; text = "No opam switch metadata here: " ^ report }
        | entries ->
            let packages =
              List.filter_map
                (fun entry ->
                  Option.map
                    (fun dot ->
                      let licenses =
                        match In_channel.with_open_bin (Filename.concat (Filename.concat folder entry) "opam") In_channel.input_all with
                        | text -> Ocaml_output.licenses text
                        | exception Sys_error _ -> []
                      in
                      (String.sub entry 0 dot, String.sub entry (dot + 1) (String.length entry - dot - 1), licenses))
                    (String.index_opt entry '.'))
                (List.filter (fun entry -> not (String.ends_with ~suffix:".base" entry)) (List.sort compare (Array.to_list entries)))
            in
            let family (_, _, licenses) = Ocaml_output.strictest licenses in
            Ok
              {
                families =
                  List.filter_map
                    (fun kind ->
                      match List.length (List.filter (fun package -> family package = kind) packages) with
                      | 0 -> None
                      | count -> Some { family = kind; count })
                    [ Ocaml_output.Permissive; Linking_exception; Weak_copyleft; Unknown; Strong_copyleft ];
                packages = List.map (fun ((name, version, licenses) as package) -> { name; version; licenses; family = family package }) packages;
              });
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("ocaml", ocaml) ]
