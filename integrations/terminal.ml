(** A task the project declares: how the person calls it, the shell command, and the file it came from. *)
type task = { label : string; command : string; source : string }

(** Why a terminal call failed. *)
type error = Empty_command | Unknown_task of string

let execute root ~seconds command =
  let limit = 200 * 1024 in
  let started = Unix.gettimeofday () in
  let reading, writing = Unix.pipe ~cloexec:true () in
  match Unix.fork () with
  | 0 -> (
      try
        ignore (Unix.setsid ());
        Unix.chdir root;
        Unix.dup2 ~cloexec:false (Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0) Unix.stdin;
        Unix.dup2 ~cloexec:false writing Unix.stdout;
        Unix.dup2 ~cloexec:false writing Unix.stderr;
        Unix.execv "/bin/sh" [| "/bin/sh"; "-c"; command |]
      with _ -> Unix._exit 127)
  | child ->
      Unix.close writing;
      let output = Buffer.create 4096 and chunk = Bytes.create 65536 in
      let deadline = started +. float_of_int seconds in
      let rec drain total =
        let left = deadline -. Unix.gettimeofday () in
        if left <= 0. then (`Timed_out, total)
        else
          match Unix.select [ reading ] [] [] left with
          | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain total
          | [], _, _ -> (`Timed_out, total)
          | _ -> (
              match Unix.read reading chunk 0 (Bytes.length chunk) with
              | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain total
              | 0 -> (`Finished, total)
              | n ->
                  Buffer.add_subbytes output chunk 0 (max 0 (min n (limit - Buffer.length output)));
                  drain (total + n))
      in
      let ending, total = drain 0 in
      Unix.close reading;
      (match ending with `Timed_out -> ( try Unix.kill (-child) Sys.sigkill with Unix.Unix_error _ -> ()) | `Finished -> ());
      let rec reap () = match Unix.waitpid [] child with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
      let status = reap () in
      let signalled signal =
        128
        + Option.value ~default:0
            (List.assoc_opt signal
               [
                 (Sys.sighup, 1); (Sys.sigint, 2); (Sys.sigquit, 3); (Sys.sigabrt, 6); (Sys.sigkill, 9);
                 (Sys.sigsegv, 11); (Sys.sigpipe, 13); (Sys.sigalrm, 14); (Sys.sigterm, 15);
               ])
      in
      let code, timed_out =
        match (ending, status) with
        | `Timed_out, _ -> (124, `Assoc [ ("seconds", `Int seconds) ])
        | `Finished, Unix.WEXITED code -> (code, `Null)
        | `Finished, (Unix.WSIGNALED signal | Unix.WSTOPPED signal) -> (signalled signal, `Null)
      in
      let raw = Buffer.contents output in
      let text = Buffer.create (String.length raw) in
      let rec decode i =
        if i < String.length raw then (
          let decoded = String.get_utf_8_uchar raw i in
          Buffer.add_utf_8_uchar text (Uchar.utf_decode_uchar decoded);
          decode (i + Uchar.utf_decode_length decoded))
      in
      decode 0;
      `Assoc
        [
          ("exitCode", `Int code);
          ("output", `String (Buffer.contents text));
          ("durationMs", `Int (int_of_float ((Unix.gettimeofday () -. started) *. 1000.)));
          ("timedOut", timed_out);
          ("truncated", if total > limit then `Assoc [ ("shownBytes", `Int limit); ("totalBytes", `Int total) ] else `Null);
        ]

let tasks root =
  let contents name = match In_channel.with_open_bin (Filename.concat root name) In_channel.input_all with exception Sys_error _ -> None | text -> Some text in
  let shell word =
    if word <> "" && String.for_all (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' | ':' | '/' -> true | _ -> false) word then word
    else Filename.quote word
  in
  let dune =
    Option.fold ~none:[]
      ~some:(fun _ ->
        [
          { label = "dune: build"; command = "dune build"; source = "dune-project" };
          { label = "dune: test"; command = "dune test"; source = "dune-project" };
        ])
      (contents "dune-project")
  in
  let npm =
    Option.fold ~none:[]
      ~some:(fun text ->
        match Yojson.Safe.Util.(to_assoc (member "scripts" (Yojson.Safe.from_string text))) with
        | exception (Yojson.Json_error _ | Yojson.Safe.Util.Type_error _) -> []
        | scripts -> List.map (fun (script, _) -> { label = "npm: " ^ script; command = "npm run " ^ shell script; source = "package.json" }) scripts)
      (contents "package.json")
  in
  let make =
    Option.fold ~none:[]
      ~some:(fun text ->
        List.sort_uniq compare
          (List.concat_map
             (fun line ->
               match String.index_opt line ':' with
               | Some colon
                 when line <> ""
                      && not (List.mem line.[0] [ ' '; '\t'; '#'; '.' ])
                      && (not (String.contains (String.sub line 0 colon) '='))
                      && not (colon + 1 < String.length line && line.[colon + 1] = '=') ->
                   List.filter_map
                     (fun target ->
                       if target = "" || String.contains target '%' || String.contains target '$' || target.[0] = '.' then None
                       else Some { label = "make: " ^ target; command = "make " ^ shell target; source = "Makefile" })
                     (String.split_on_char ' ' (String.sub line 0 colon))
               | _ -> [])
             (String.split_on_char '\n' text)))
      (contents "Makefile")
  in
  dune @ npm @ make

let terminal () =
  let root = Sys.getcwd () in
  let seconds arguments = max 1 (min 3600 (Tool.number arguments "timeout" ~default:60)) in
  let timeout_field = Tool.optional "timeout" `Integer "How many seconds to wait, 60 by default" in
  let failure = function
    | `Tool (failure : Tool.failure) -> failure
    | `Terminal Empty_command -> { Tool.code = "empty_command"; id = `Null; text = "Empty command" }
    | `Terminal (Unknown_task name) -> { Tool.code = "unknown_task"; id = `String name; text = "No task " ^ name }
  in
  [
    {
      Tool.name = "run_command";
      about = "Run a shell command (/bin/sh -c) in the project root.";
      access = Tool.Changes;
      fields = [ Tool.required "command" `String "The command"; timeout_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "command") (fun command ->
                 if String.trim command = "" then Error (`Terminal Empty_command) else Ok (execute root ~seconds:(seconds arguments) command))));
    };
    {
      name = "list_tasks";
      about = "Project tasks: dune build/test, npm scripts from package.json, make targets from the Makefile.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "tasks",
                   `List
                     (List.map
                        (fun task -> `Assoc [ ("name", `String task.label); ("command", `String task.command); ("source", `String task.source) ])
                        (tasks root)) );
               ]));
    };
    {
      name = "run_task";
      about = "Run a project task by its name from list_tasks.";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "The task name, for example \"dune: build\""; timeout_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "name") (fun name ->
                 Result.map
                   (fun task -> execute root ~seconds:(seconds arguments) task.command)
                   (Option.to_result ~none:(`Terminal (Unknown_task name)) (List.find_opt (fun task -> task.label = name) (tasks root))))));
    };
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("terminal", terminal) ]
