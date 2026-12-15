(** Why a debug call failed. *)
type error =
  | No_session  (** No session was started yet. *)
  | Unknown_session of int
  | No_target  (** Neither a program nor a command was given. *)
  | Both_targets  (** Both a program and a command were given. *)
  | No_process  (** An attach without a port or a pid. *)
  | Bad_lines of Yojson.Safe.t  (** [lines] is not a list of line numbers or of [{line, condition?, logMessage?}]. *)
  | Bad_number of string  (** The argument is not a whole number. *)
  | Adapter_missing of { language : Debug_adapter.t; needs : string; install : string }
  | Adapter_installing of Debug_adapter.t
  | Adapter_install_failed of { language : Debug_adapter.t; error : Debug_adapter.fetch_error }
  | Evaluate_unsupported of Debug_adapter.t  (** The adapter cannot evaluate expressions (earlybird). *)

(** Where TeaIDE's own install of a language's adapter into its cache stands. *)
type install = Installing | Install_failed of Debug_adapter.fetch_error

let debug () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = Sys.getcwd () in
  let sessions : Debug_session.t list ref = ref [] in
  let breakpoints : (string * Debug_session.breakpoint list) list ref = ref [] in
  let installs : (Debug_adapter.t * install) list ref = ref [] and installing = Mutex.create () in
  at_exit (fun () ->
      List.iter (fun session -> match Debug_session.state session with Ended _ -> () | Starting | Running | Stopped _ -> Debug_session.stop session) !sessions);
  let absolute path = String.concat "/" (root :: List.filter (fun part -> part <> "" && part <> ".") (String.split_on_char '/' path)) in
  let relative path =
    let prefix = root ^ "/" in
    if String.starts_with ~prefix path then String.sub path (String.length prefix) (String.length path - String.length prefix) else path
  in
  let wanted () = List.map (fun (path, lines) -> (absolute path, lines)) !breakpoints in
  let integer arguments key =
    match Yojson.Safe.Util.member key arguments with
    | `Null -> Ok None
    | `Int number -> Ok (Some number)
    | `String text -> Option.fold ~none:(Error (`Debug (Bad_number key))) ~some:(fun number -> Ok (Some number)) (int_of_string_opt (String.trim text))
    | _ -> Error (`Debug (Bad_number key))
  in
  let needed arguments key =
    Result.bind (integer arguments key) (fun found ->
        Option.to_result ~none:(`Tool { Tool.code = "missing_argument"; id = `String key; text = "Missing numeric argument " ^ key }) found)
  in
  let chosen arguments =
    Result.bind (integer arguments "session") (function
      | Some id ->
          Option.to_result ~none:(`Debug (Unknown_session id))
            (List.find_opt (fun (session : Debug_session.t) -> session.order.id = id) !sessions)
      | None ->
          Option.to_result ~none:(`Debug No_session)
            (Option.fold ~none:(List.nth_opt (List.rev !sessions) 0) ~some:Option.some
               (List.find_opt
                  (fun session -> match Debug_session.state session with Ended _ -> false | Starting | Running | Stopped _ -> true)
                  (List.rev !sessions))))
  in
  let readied language =
    let rec ask attempt =
      match Debug_adapter.locate ~root language with
      | Debug_adapter.Ready ready -> Ok ready
      | Absent (Missing { needs; install }) -> Error (`Debug (Adapter_missing { language; needs; install }))
      | Absent (Fetchable fetch) -> (
          match (Mutex.protect installing (fun () -> List.assoc_opt language !installs), attempt) with
          | Some (Install_failed error), _ ->
              Mutex.protect installing (fun () -> installs := List.remove_assoc language !installs);
              Error (`Debug (Adapter_install_failed { language; error }))
          | Some Installing, `Waited -> Error (`Debug (Adapter_installing language))
          | Some Installing, `First ->
              let deadline = Unix.gettimeofday () +. 15. in
              let rec wait () =
                match Mutex.protect installing (fun () -> List.assoc_opt language !installs) with
                | Some Installing when Unix.gettimeofday () < deadline ->
                    Thread.delay 0.1;
                    wait ()
                | Some Installing | Some (Install_failed _) | None -> ()
              in
              wait ();
              ask `Waited
          | None, _ ->
              Mutex.protect installing (fun () -> installs := (language, Installing) :: !installs);
              ignore
                (Thread.create
                   (fun () ->
                     let outcome = Debug_adapter.install fetch in
                     Mutex.protect installing (fun () ->
                         installs :=
                           Result.fold
                             ~ok:(fun () -> List.remove_assoc language !installs)
                             ~error:(fun (`Fetch error) -> (language, Install_failed error) :: List.remove_assoc language !installs)
                             outcome))
                   ());
              ask `First)
    in
    ask `First
  in
  let failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Adapter (Debug_adapter.Unknown_language language) ->
        { Tool.code = "unknown_language"; id = `String language; text = "No debug adapter for " ^ language ^ "; use node, python, ocaml or native" }
    | `Adapter (Unguessable command) ->
        { Tool.code = "language_unguessable"; id = `String command; text = "Cannot tell the language of " ^ command ^ "; pass language" }
    | `Adapter Empty_command -> { Tool.code = "empty_command"; id = `Null; text = "Empty command" }
    | `Adapter (Command_unsupported { language; command }) ->
        {
          Tool.code = "command_unsupported";
          id = `Assoc [ ("language", `String (Debug_adapter.name language)); ("command", `String command) ];
          text = Printf.sprintf "The %s adapter cannot run %s; pass program instead" (Debug_adapter.name language) command;
        }
    | `Adapter (Attach_unsupported { language; process }) ->
        {
          Tool.code = "attach_unsupported";
          id =
            `Assoc
              [
                ("language", `String (Debug_adapter.name language));
                (match process with Debug_adapter.Port port -> ("port", `Int port) | Pid pid -> ("pid", `Int pid));
              ];
          text = Printf.sprintf "The %s adapter cannot attach this way" (Debug_adapter.name language);
        }
    | `Debug No_session -> { Tool.code = "no_session"; id = `Null; text = "No debug session; start one with debug_launch" }
    | `Debug (Unknown_session id) -> Tool.unknown "session" (`Int id)
    | `Debug No_target -> { Tool.code = "missing_program"; id = `Null; text = "Pass program or command" }
    | `Debug Both_targets -> { Tool.code = "program_and_command"; id = `Null; text = "Pass program or command, not both" }
    | `Debug No_process -> { Tool.code = "missing_port_or_pid"; id = `Null; text = "Pass port or pid" }
    | `Debug (Bad_lines given) -> { Tool.code = "invalid_lines"; id = Yojson.Safe.to_basic given; text = "lines must be line numbers or {line, condition?, logMessage?}" }
    | `Debug (Bad_number key) -> { Tool.code = "not_a_number"; id = `String key; text = key ^ " must be a whole number" }
    | `Debug (Adapter_missing { language; needs; install }) ->
        {
          Tool.code = "adapter_missing";
          id = `Assoc [ ("language", `String (Debug_adapter.name language)); ("needs", `String needs); ("install", `String install) ];
          text = Printf.sprintf "No %s debug adapter: %s is missing; install it with: %s" (Debug_adapter.name language) needs install;
        }
    | `Debug (Adapter_installing language) ->
        {
          Tool.code = "adapter_installing";
          id = `String (Debug_adapter.name language);
          text = Printf.sprintf "The %s debug adapter is being installed; try again shortly" (Debug_adapter.name language);
        }
    | `Debug (Adapter_install_failed { language; error }) ->
        let cause, text =
          match error with
          | Debug_adapter.Unrunnable { program; report } -> (`Assoc [ ("program", `String program); ("report", `String report) ], program ^ ": " ^ report)
          | Failed { step; code } -> (`Assoc [ ("step", `String step); ("exitCode", `Int code) ], Printf.sprintf "%s exited with %d" step code)
          | Mismatched { expected; found } -> (`Assoc [ ("expected", `String expected); ("found", `String found) ], "checksum mismatch")
        in
        {
          Tool.code = "adapter_install_failed";
          id = `Assoc [ ("language", `String (Debug_adapter.name language)); ("cause", cause) ];
          text = Printf.sprintf "Installing the %s debug adapter failed: %s" (Debug_adapter.name language) text;
        }
    | `Debug (Evaluate_unsupported language) ->
        {
          Tool.code = "evaluate_unsupported";
          id = `String (Debug_adapter.name language);
          text = Printf.sprintf "The %s debug adapter cannot evaluate expressions; read debug_variables instead" (Debug_adapter.name language);
        }
    | `Session (Debug_session.Unstartable { program; report }) ->
        { Tool.code = "adapter_unstartable"; id = `Assoc [ ("program", `String program); ("report", `String report) ]; text = "Cannot start " ^ program ^ ": " ^ report }
    | `Session (Unannounced { tail }) ->
        {
          Tool.code = "adapter_unannounced";
          id = `Assoc [ ("tail", Option.fold ~none:`Null ~some:(fun line -> `String line) tail) ];
          text = "The debug adapter printed no port";
        }
    | `Session (Unreachable { port; report }) ->
        { Tool.code = "adapter_unreachable"; id = `Assoc [ ("port", `Int port); ("report", `String report) ]; text = "Cannot reach the debug adapter: " ^ report }
    | `Session (Lost { tail }) ->
        {
          Tool.code = "adapter_exited";
          id = `Assoc [ ("tail", Option.fold ~none:`Null ~some:(fun line -> `String line) tail) ];
          text = "The debug adapter went away" ^ Option.fold ~none:"" ~some:(fun line -> ": " ^ line) tail;
        }
    | `Session Not_stopped -> { Tool.code = "not_stopped"; id = `Null; text = "The program is not stopped" }
    | `Session Not_running -> { Tool.code = "not_running"; id = `Null; text = "The program is not running" }
    | `Session No_threads -> { Tool.code = "no_threads"; id = `Null; text = "The program has no threads to pause" }
    | `Wire Debug_wire.Closed -> { Tool.code = "adapter_closed"; id = `Null; text = "The debug adapter closed the connection" }
    | `Wire (Refused { command; message }) ->
        { Tool.code = "adapter_refused"; id = `Assoc [ ("command", `String command); ("message", `String message) ]; text = command ^ ": " ^ message }
    | `Wire (Silent { command; seconds }) ->
        {
          Tool.code = "adapter_timeout";
          id = `Assoc [ ("command", `String command); ("seconds", `Float seconds) ];
          text = Printf.sprintf "The debug adapter did not answer %s in %.0f s" command seconds;
        }
  in
  let reading (session : Debug_session.t) =
    let known =
      [
        ("session", `Int session.order.id);
        ("name", `String session.order.name);
        ("language", `String (Debug_adapter.name (Debug_adapter.language session.order.ready)));
      ]
    in
    `Assoc
      (match Debug_session.state session with
      | Starting -> known @ [ ("state", `String "starting") ]
      | Running -> known @ [ ("state", `String "running") ]
      | Ended { exit } -> known @ [ ("state", `String "ended") ] @ Option.fold ~none:[] ~some:(fun code -> [ ("exitCode", `Int code) ]) exit
      | Stopped { pause; stop; _ } ->
          let frames = Result.fold ~ok:snd ~error:(fun _ -> []) (Debug_session.frames session) in
          let place (frame : Debug_session.frame) = Option.fold ~none:frame.source ~some:relative frame.path in
          known
          @ [ ("state", `String "stopped"); ("stop", `Int stop); ("reason", `String pause.reason) ]
          @ Option.fold ~none:[] ~some:(fun text -> [ ("description", `String text) ]) pause.text
          @ [ ("thread", `Int pause.thread) ]
          @ Option.fold ~none:[]
              ~some:(fun (frame : Debug_session.frame) ->
                [ ("path", `String (place frame)); ("line", `Int frame.line); ("column", `Int frame.column) ]
                @ Option.fold ~none:[]
                    ~some:(fun code -> [ ("code", `String (String.trim code)) ])
                    (Option.bind frame.path (fun path ->
                         match In_channel.with_open_bin path In_channel.input_all with
                         | exception Sys_error _ -> None
                         | text -> List.nth_opt (String.split_on_char '\n' text) (frame.line - 1))))
              (List.nth_opt frames 0)
          @ [
              ( "frames",
                `List
                  (List.map
                     (fun (frame : Debug_session.frame) ->
                       `Assoc
                         [
                           ("id", `Int frame.id);
                           ("name", `String frame.name);
                           ("path", `String (place frame));
                           ("line", `Int frame.line);
                           ("column", `Int frame.column);
                         ])
                     frames) );
            ])
  in
  let listing paths =
    let live = List.filter (fun session -> match Debug_session.state session with Ended _ -> false | Starting | Running | Stopped _ -> true) !sessions in
    `Assoc
      [
        ( "breakpoints",
          `List
            (List.concat_map
               (fun (path, lines) ->
                 let marks = List.concat_map (fun session -> Debug_session.marks session (absolute path)) live in
                 List.mapi
                   (fun index (breakpoint : Debug_session.breakpoint) ->
                     let answers = List.filter_map (fun marks -> List.nth_opt marks index) marks in
                     let verdict =
                       match
                         ( List.find_opt (fun (mark : Debug_session.mark) -> mark.verdict = Bound) answers,
                           List.find_opt (fun (mark : Debug_session.mark) -> mark.verdict = Unbound) answers )
                       with
                       | Some mark, _ -> [ ("state", `String "bound") ] @ Option.fold ~none:[] ~some:(fun line -> [ ("placedLine", `Int line) ]) mark.placed
                       | None, Some mark -> [ ("state", `String "unbound") ] @ Option.fold ~none:[] ~some:(fun reason -> [ ("reason", `String reason) ]) mark.reason
                       | None, None -> [ ("state", `String "pending") ]
                     in
                     `Assoc
                       ([ ("path", `String path); ("line", `Int breakpoint.line) ]
                       @ Option.fold ~none:[] ~some:(fun condition -> [ ("condition", `String condition) ]) breakpoint.condition
                       @ Option.fold ~none:[] ~some:(fun message -> [ ("logMessage", `String message) ]) breakpoint.message
                       @ verdict))
                   lines)
               (List.filter (fun (path, _) -> List.mem path paths || paths = []) !breakpoints)) );
      ]
  in
  let started order =
    Result.map
      (fun session ->
        sessions :=
          if List.exists (fun (known : Debug_session.t) -> known.order.id = order.Debug_session.id) !sessions then
            List.map (fun (known : Debug_session.t) -> if known.order.id = order.id then session else known) !sessions
          else !sessions @ [ session ];
        Debug_session.settle session ~seconds:1.;
        reading session)
      (Debug_session.start ~root ~wanted order)
  in
  let opened ~name language plan =
    Result.bind (readied language) (fun ready ->
        Result.bind (Debug_adapter.configuration ~root ~name ready plan) (fun configuration ->
            started
              {
                Debug_session.id = 1 + List.fold_left (fun most (session : Debug_session.t) -> max most session.order.id) 0 !sessions;
                name;
                ready;
                plan;
                configuration;
              }))
  in
  let stepped command ~seconds arguments =
    Result.bind (chosen arguments) (fun session ->
        Result.map
          (fun () ->
            Debug_session.settle session ~seconds;
            reading session)
          (Debug_session.resume session command))
  in
  let session_field = By_fields.optional "session" `Integer "The session id from debug_launch; the latest live session by default" in
  let tools =
    [
      {
        By_fields.name = "debug_launch";
        about =
          "Start a program under the debugger and return its session. Node/TypeScript runs on js-debug, Python on debugpy, OCaml \
           bytecode on earlybird, C/C++/Rust/Swift on lldb-dap. Breakpoints set before are applied first.";
        access = Tool.Changes;
        fields =
          [
            By_fields.optional "name" `String "A name for the session; the program or command by default";
            By_fields.optional "language" `String "node, python, ocaml or native; guessed from the program or command when left out";
            By_fields.optional "program" `String "The file to run, from the project root, for example src/server.js";
            By_fields.optional "command" `String "A command line to run instead of program, for example \"npm run dev\" or \"python3 -m app\"";
            By_fields.optional "args" `Strings "Arguments for the program";
            By_fields.optional "cwd" `String "The working folder from the project root; the root by default";
            By_fields.optional "stopOnEntry" `Boolean "Pause before the first line";
          ];
        run =
          (fun arguments ->
            Result.map_error failure
              (let ( let* ) = Result.bind in
               let* target =
                 match (By_fields.text arguments "program", By_fields.text arguments "command") with
                 | Some program, None ->
                     Result.map
                       (fun path ->
                         Debug_adapter.Program
                           {
                             path = absolute path;
                             arguments =
                               (match Yojson.Safe.Util.member "args" arguments with
                               | `List items -> List.filter_map Yojson.Safe.Util.to_string_option items
                               | `String text -> Debug_adapter.words text
                               | _ -> []);
                           })
                       (Files.inside program)
                 | None, Some command -> Ok (Debug_adapter.Command command)
                 | None, None -> Error (`Debug No_target)
                 | Some _, Some _ -> Error (`Debug Both_targets)
               in
               let* language = Option.fold ~none:(Debug_adapter.guess target) ~some:Debug_adapter.of_name (By_fields.text arguments "language") in
               let* cwd = Option.fold ~none:(Ok root) ~some:(fun cwd -> Result.map absolute (Files.inside cwd)) (By_fields.text arguments "cwd") in
               let entry =
                 match Yojson.Safe.Util.member "stopOnEntry" arguments with
                 | `Bool true | `String "true" -> Debug_adapter.Pause_at_entry
                 | _ -> Debug_adapter.Run_from_entry
               in
               let name =
                 Option.value
                   ~default:(match target with Debug_adapter.Program { path; _ } -> relative path | Command command -> command)
                   (By_fields.text arguments "name")
               in
               opened ~name language (Debug_adapter.Launch { target; cwd; entry })));
      };
      {
        name = "debug_attach";
        about = "Attach the debugger to a running process: by the port its debugger listens on (node --inspect, debugpy --listen) or by its pid.";
        access = Tool.Changes;
        fields =
          [
            By_fields.required "language" `String "node, python or native";
            By_fields.optional "port" `Integer "The debug port on 127.0.0.1";
            By_fields.optional "pid" `Integer "The process id";
            By_fields.optional "name" `String "A name for the session";
          ];
        run =
          (fun arguments ->
            Result.map_error failure
              (let ( let* ) = Result.bind in
               let* language = Result.bind (By_fields.argument arguments "language") Debug_adapter.of_name in
               let* port = integer arguments "port" in
               let* pid = integer arguments "pid" in
               let* process =
                 match (port, pid) with
                 | Some port, _ -> Ok (Debug_adapter.Port port)
                 | None, Some pid -> Ok (Debug_adapter.Pid pid)
                 | None, None -> Error (`Debug No_process)
               in
               let name =
                 Option.value
                   ~default:(match process with Port port -> Printf.sprintf "port %d" port | Pid pid -> Printf.sprintf "pid %d" pid)
                   (By_fields.text arguments "name")
               in
               opened ~name language (Debug_adapter.Attach process)));
      };
      {
        name = "debug_sessions";
        about = "Debug sessions, newest last, with their state.";
        access = Tool.Reads;
        fields = [];
        run =
          (fun _ ->
            Ok
              (`Assoc
                 [
                   ( "sessions",
                     `List
                       (List.map
                          (fun (session : Debug_session.t) ->
                            `Assoc
                              [
                                ("session", `Int session.order.id);
                                ("name", `String session.order.name);
                                ("language", `String (Debug_adapter.name (Debug_adapter.language session.order.ready)));
                                ( "state",
                                  `String
                                    (match Debug_session.state session with
                                    | Starting -> "starting"
                                    | Running -> "running"
                                    | Stopped _ -> "stopped"
                                    | Ended _ -> "ended") );
                                ("adapter", `String (Debug_adapter.described session.order.ready));
                              ])
                          !sessions) );
                 ]));
      };
      {
        name = "debug_adapters";
        about = "Debug adapters per language: ready, missing (with the install command), installable into TeaIDE's cache, or installing.";
        access = Tool.Reads;
        fields = [];
        run =
          (fun _ ->
            Ok
              (`Assoc
                 [
                   ( "adapters",
                     `List
                       (List.map
                          (fun language ->
                            `Assoc
                              (("language", `String (Debug_adapter.name language))
                              ::
                              (match
                                 (Mutex.protect installing (fun () -> List.assoc_opt language !installs), Debug_adapter.locate ~root language)
                               with
                              | _, Ready ready -> [ ("state", `String "ready"); ("adapter", `String (Debug_adapter.described ready)) ]
                              | Some Installing, Absent _ -> [ ("state", `String "installing") ]
                              | Some (Install_failed error), Absent _ ->
                                  [ ("state", `String "failed"); ("error", (Tool.coded (failure (`Debug (Adapter_install_failed { language; error }))) :> Yojson.Safe.t)) ]
                              | None, Absent (Missing { needs; install }) ->
                                  [ ("state", `String "missing"); ("needs", `String needs); ("install", `String install) ]
                              | None, Absent (Fetchable (Download { url; _ })) -> [ ("state", `String "installable"); ("source", `String url) ]
                              | None, Absent (Fetchable (Environment { package; _ })) ->
                                  [ ("state", `String "installable"); ("source", `String package) ])))
                          [ Debug_adapter.Node; Python; Ocaml; Native ]) );
                 ]));
      };
      {
        name = "debug_set_breakpoints";
        about = "Replace the breakpoints of a file; an empty list clears them. They apply to running sessions and to every session started later.";
        access = Tool.Changes;
        fields =
          [
            By_fields.required "path" `String "The file, from the project root";
            By_fields.required "lines" `Objects "Line numbers from 1, or {line, condition?, logMessage?} objects; also \"3, 12\"";
          ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (Result.bind (By_fields.argument arguments "path") Files.inside) (fun given ->
                   let path = relative (absolute given) in
                   let lines = Yojson.Safe.Util.member "lines" arguments in
                   let parsed =
                     match lines with
                     | `String text ->
                         List.fold_right
                           (fun item rest ->
                             Option.bind rest (fun rest ->
                                 Option.map
                                   (fun line -> { Debug_session.line; condition = None; message = None } :: rest)
                                   (int_of_string_opt (String.trim item))))
                           (List.filter (fun item -> String.trim item <> "") (String.split_on_char ',' text))
                           (Some [])
                     | `List items ->
                         List.fold_right
                           (fun item rest ->
                             Option.bind rest (fun rest ->
                                 let text key = match item with `Assoc fields -> Option.bind (List.assoc_opt key fields) Yojson.Safe.Util.to_string_option | _ -> None in
                                 Option.map
                                   (fun line -> { Debug_session.line; condition = text "condition"; message = text "logMessage" } :: rest)
                                   (match item with
                                   | `Int line -> Some line
                                   | `String line -> int_of_string_opt line
                                   | `Assoc _ -> Yojson.Safe.Util.(to_int_option (member "line" item))
                                   | _ -> None)))
                           items (Some [])
                     | _ -> None
                   in
                   Option.fold ~none:(Error (`Debug (Bad_lines lines)))
                     ~some:(fun parsed ->
                       breakpoints := List.remove_assoc path !breakpoints @ (match parsed with [] -> [] | _ -> [ (path, parsed) ]);
                       List.iter (fun session -> Debug_session.replace session (absolute path) parsed) !sessions;
                       Ok (listing [ path ]))
                     parsed)));
      };
      {
        name = "debug_breakpoints";
        about = "Every breakpoint with its state: bound (with the line it landed on), unbound (with the adapter's reason) or pending until a session runs.";
        access = Tool.Reads;
        fields = [];
        run = (fun _ -> Ok (listing []));
      };
      {
        name = "debug_continue";
        about = "Resume a stopped program; returns its state once it stops again or ends, or after a moment while it runs.";
        access = Tool.Changes;
        fields = [ session_field ];
        run = (fun arguments -> Result.map_error failure (stepped "continue" ~seconds:1.5 arguments));
      };
      {
        name = "debug_pause";
        about = "Pause a running program.";
        access = Tool.Changes;
        fields = [ session_field ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (chosen arguments) (fun session ->
                   Result.map
                     (fun () ->
                       Debug_session.settle session ~seconds:3.;
                       reading session)
                     (Debug_session.pause session))));
      };
      {
        name = "debug_step_over";
        about = "Run the stopped thread to the next line, stepping over calls.";
        access = Tool.Changes;
        fields = [ session_field ];
        run = (fun arguments -> Result.map_error failure (stepped "next" ~seconds:5. arguments));
      };
      {
        name = "debug_step_in";
        about = "Step into the call on the current line.";
        access = Tool.Changes;
        fields = [ session_field ];
        run = (fun arguments -> Result.map_error failure (stepped "stepIn" ~seconds:5. arguments));
      };
      {
        name = "debug_step_out";
        about = "Run until the current function returns.";
        access = Tool.Changes;
        fields = [ session_field ];
        run = (fun arguments -> Result.map_error failure (stepped "stepOut" ~seconds:5. arguments));
      };
      {
        name = "debug_restart";
        about = "Stop the session's program and start it again the same way, under the same session id.";
        access = Tool.Changes;
        fields = [ session_field ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (chosen arguments) (fun session ->
                   Debug_session.stop session;
                   started session.order)));
      };
      {
        name = "debug_stop";
        about = "End the session: a launched program is terminated, an attached one is left running.";
        access = Tool.Changes;
        fields = [ session_field ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.map
                 (fun session ->
                   Debug_session.stop session;
                   reading session)
                 (chosen arguments)));
      };
      {
        name = "debug_state";
        about =
          "Whether the program runs or is stopped; when stopped, why, the thread, the current file, line and code, and the call stack \
           (frames with ids for debug_scopes and debug_evaluate). {state: idle} before any session.";
        access = Tool.Reads;
        fields = [ session_field ];
        run =
          (fun arguments ->
            match chosen arguments with
            | Ok session -> Ok (reading session)
            | Error (`Debug No_session) -> Ok (`Assoc [ ("state", `String "idle") ])
            | Error other -> Error (failure other));
      };
      {
        name = "debug_scopes";
        about = "The variable scopes of a frame of the stopped program (locals, globals…), each with a reference for debug_variables.";
        access = Tool.Reads;
        fields = [ session_field; By_fields.required "frame" `Integer "A frame id from debug_state" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (chosen arguments) (fun session ->
                   Result.bind (needed arguments "frame") (fun frame ->
                       Result.map
                         (fun reply ->
                           `Assoc
                             [
                               ( "scopes",
                                 `List
                                   (List.map
                                      (fun scope ->
                                        `Assoc
                                          [
                                            ("name", `String (Lsp_json.text (Lsp_json.member "name" scope)));
                                            ("reference", `Int (Option.value ~default:0 (Lsp_json.number (Lsp_json.member "variablesReference" scope))));
                                            ("expensive", `Bool (Lsp_json.member "expensive" scope = `Bool true));
                                          ])
                                      (Lsp_json.items (Lsp_json.member "scopes" reply))) );
                             ])
                         (Debug_session.ask session ~stopped:`Needed "scopes" (`Assoc [ ("frameId", `Int frame) ]))))));
      };
      {
        name = "debug_variables";
        about = "The variables under a reference from debug_scopes, debug_variables or debug_evaluate; a variable with a reference expands.";
        access = Tool.Reads;
        fields = [ session_field; By_fields.required "reference" `Integer "A variables reference" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (chosen arguments) (fun session ->
                   Result.bind (needed arguments "reference") (fun reference ->
                       Result.map
                         (fun reply ->
                           `Assoc
                             [
                               ( "variables",
                                 `List
                                   (List.filteri
                                      (fun index _ -> index < 300)
                                      (List.map
                                         (fun variable ->
                                           let reference = Option.value ~default:0 (Lsp_json.number (Lsp_json.member "variablesReference" variable)) in
                                           `Assoc
                                             ([
                                                ("name", `String (Lsp_json.text (Lsp_json.member "name" variable)));
                                                ("value", `String (Lsp_json.text (Lsp_json.member "value" variable)));
                                                ("type", `String (Lsp_json.text (Lsp_json.member "type" variable)));
                                              ]
                                             @ if reference > 0 then [ ("reference", `Int reference) ] else []))
                                         (Lsp_json.items (Lsp_json.member "variables" reply)))) );
                             ])
                         (Debug_session.ask session ~stopped:`Optional "variables" (`Assoc [ ("variablesReference", `Int reference) ]))))));
      };
      {
        name = "debug_evaluate";
        about = "Evaluate an expression in a frame of the stopped program (the top frame by default), or globally while it runs.";
        access = Tool.Changes;
        fields = [ session_field; By_fields.optional "frame" `Integer "A frame id from debug_state"; By_fields.required "expression" `String "The expression" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind
                 (Result.bind (chosen arguments) (fun (session : Debug_session.t) ->
                      match session.order.ready with
                      | Debug_adapter.Earlybird _ -> Error (`Debug (Evaluate_unsupported Debug_adapter.Ocaml))
                      | Js_debug _ | Debugpy _ | Lldb _ -> Ok session))
                 (fun session ->
                   Result.bind (By_fields.argument arguments "expression") (fun expression ->
                       Result.bind (integer arguments "frame") (fun frame ->
                           let frame =
                             match frame with
                             | Some _ -> frame
                             | None ->
                                 Result.fold ~error:(fun _ -> None)
                                   ~ok:(fun (_, frames) -> Option.map (fun (frame : Debug_session.frame) -> frame.id) (List.nth_opt frames 0))
                                   (Debug_session.frames session)
                           in
                           Result.map
                             (fun reply ->
                               let reference = Option.value ~default:0 (Lsp_json.number (Lsp_json.member "variablesReference" reply)) in
                               `Assoc
                                 ([
                                    ("result", `String (Lsp_json.text (Lsp_json.member "result" reply)));
                                    ("type", `String (Lsp_json.text (Lsp_json.member "type" reply)));
                                  ]
                                 @ if reference > 0 then [ ("reference", `Int reference) ] else []))
                             (Debug_session.ask session
                                ~stopped:(Option.fold ~none:`Optional ~some:(fun _ -> `Needed) frame)
                                "evaluate"
                                (`Assoc
                                   ([ ("expression", `String expression); ("context", `String "repl") ]
                                   @ Option.fold ~none:[] ~some:(fun frame -> [ ("frameId", `Int frame) ]) frame))))))));
      };
      {
        name = "debug_output";
        about = "The debug console: what the program printed (stdout, stderr) and the adapter's messages, newest last.";
        access = Tool.Reads;
        fields = [ session_field; By_fields.optional "tail" `Integer "How many last lines, 200 by default" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.map
                 (fun session ->
                   `Assoc
                     [
                       ( "lines",
                         `List
                           (List.map
                              (fun (line : Debug_session.line) -> `Assoc [ ("category", `String line.category); ("text", `String line.text) ])
                              (Debug_session.output session (By_fields.number arguments "tail" ~default:200))) );
                     ])
                 (chosen arguments)));
      };
    ]
  in
  List.map
    (fun (tool : By_fields.t) ->
      {
        tool with
        run =
          (fun arguments ->
            try tool.run arguments
            with Yojson.Safe.Util.Type_error (report, _) ->
              Error { Tool.code = "mistyped_arguments"; id = `String report; text = "Wrong arguments: " ^ report });
      })
    tools

let servers : (string * (unit -> By_fields.t list)) list = [ ("debug", debug) ]
