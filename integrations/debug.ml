open Jsonkit.Primitives

(** Why a debug call failed. *)
type error =
  | No_session  (** No session was started yet. *)
  | Unknown_session of int
  | No_target  (** Neither a program nor a command was given. *)
  | Both_targets  (** Both a program and a command were given. *)
  | No_process  (** An attach without a port or a pid. *)
  | Bad_lines of Derived.Foreign.t  (** [lines] is not a list of line numbers or of [{line, condition?, logMessage?}]. *)
  | Adapter_missing of { language : Debug_adapter.t; needs : string; install : string }
  | Adapter_installing of Debug_adapter.t
  | Adapter_install_failed of { language : Debug_adapter.t; error : Debug_adapter.fetch_error }
  | Evaluate_unsupported of Debug_adapter.t  (** The adapter cannot evaluate expressions (earlybird). *)

(** Where TeaIDE's own install of a language's adapter into its cache stands. *)
type install = Installing | Install_failed of Debug_adapter.fetch_error

(** Arguments for a program: a JSON array of texts, or one command line split as a shell splits it. *)
module Spoken = struct
  type t = Spoken of string list

  let of_json json =
    match json with
    | `String text -> Spoken (Debug_adapter.words text)
    | `List _ ->
        let (Derived.Sifted.Sifted words) = Derived.Sifted.of_json string_of_json json in
        Spoken words
    | _ -> Spoken []

  let t_jsonschema = list_jsonschema string_jsonschema
end

(** Breakpoints a model asks for: line numbers, objects with a condition or a log message, or a text such as "3, 12". *)
module Wanted = struct
  type spot = {
    line : int;
    condition : string option; [@option]
    log_message : string option; [@key "logMessage"] [@option]
  }
  [@@deriving of_json, jsonschema]

  type t = Wanted of Debug_session.breakpoint list | Unreadable of Derived.Foreign.t

  let of_json json =
    let all read items =
      Option.fold ~none:(Unreadable (Derived.Foreign.Foreign json)) ~some:(fun breakpoints -> Wanted breakpoints)
        (List.fold_right (fun item rest -> Option.bind rest (fun rest -> Option.map (fun found -> found :: rest) (read item))) items (Some []))
    in
    let plain line = { Debug_session.line; condition = None; message = None } in
    match json with
    | `String text ->
        all (fun item -> Option.map plain (int_of_string_opt (String.trim item))) (List.filter (fun item -> String.trim item <> "") (String.split_on_char ',' text))
    | `List items ->
        all
          (fun item ->
            match item with
            | `Int line -> Some (plain line)
            | `String line -> Option.map plain (int_of_string_opt line)
            | item ->
                Result.to_option
                  (Result.map
                     (fun { line; condition; log_message } -> { Debug_session.line; condition; message = log_message })
                     (Derived.Foreign.read spot_of_json (Derived.Foreign.Foreign item))))
          items
    | _ -> Unreadable (Derived.Foreign.Foreign json)

  let t_jsonschema = list_jsonschema spot_jsonschema
end

(** A program to start under the debugger. *)
type launched = {
  name : string option; [@option] [@description "A name for the session; the program or command by default"]
  language : string option; [@option] [@description "node, python, ocaml or native; guessed from the program or command when left out"]
  program : string option; [@option] [@description "The file to run, from the project root, for example src/server.js"]
  command : string option;
      [@option] [@description "A command line to run instead of program, for example \"npm run dev\" or \"python3 -m app\""]
  args : Spoken.t option; [@option] [@description "Arguments for the program"]
  cwd : string option; [@option] [@description "The working folder from the project root; the root by default"]
  stop_on_entry : Derived.Flag.t option; [@key "stopOnEntry"] [@option] [@description "Pause before the first line"]
}
[@@deriving of_json, jsonschema]

(** A process to attach the debugger to. *)
type attached = {
  language : string; [@description "node, python or native"]
  port : Derived.Number.t option; [@option] [@description "The debug port on 127.0.0.1"]
  pid : Derived.Number.t option; [@option] [@description "The process id"]
  name : string option; [@option] [@description "A name for the session"]
}
[@@deriving of_json, jsonschema]

(** Which session a call is about. *)
type chosen = { session : Derived.Number.t option [@option] [@description "The session id from debug_launch; the latest live session by default"] }
[@@deriving of_json, jsonschema]

type placing = {
  path : string; [@description "The file, from the project root"]
  lines : Wanted.t; [@description "Line numbers from 1, or {line, condition?, logMessage?} objects; also \"3, 12\""]
}
[@@deriving of_json, jsonschema]

type framed = {
  session : Derived.Number.t option; [@option] [@description "The session id from debug_launch; the latest live session by default"]
  frame : Derived.Number.t; [@description "A frame id from debug_state"]
}
[@@deriving of_json, jsonschema]

type referenced = {
  session : Derived.Number.t option; [@option] [@description "The session id from debug_launch; the latest live session by default"]
  reference : Derived.Number.t; [@description "A variables reference"]
}
[@@deriving of_json, jsonschema]

type evaluated = {
  session : Derived.Number.t option; [@option] [@description "The session id from debug_launch; the latest live session by default"]
  frame : Derived.Number.t option; [@option] [@description "A frame id from debug_state"]
  expression : string; [@description "The expression"]
}
[@@deriving of_json, jsonschema]

type tailed = {
  session : Derived.Number.t option; [@option] [@description "The session id from debug_launch; the latest live session by default"]
  tail : Derived.Number.t option; [@option] [@description "How many last lines, 200 by default"]
}
[@@deriving of_json, jsonschema]

(** Where a session is, as a client reads it. *)
type phase = Idle [@name "idle"] | Launching [@name "starting"] | Executing [@name "running"] | Paused [@name "stopped"] | Finished [@name "ended"]
[@@deriving to_json, jsonschema] [@@compact_variants]

type shown_frame = { id : int; name : string; path : string; line : int; column : int } [@@deriving to_json, jsonschema]

(** A session's state; a stopped one says why, where and its frames. *)
type reading = {
  session : int option; [@option] [@drop_default]
  name : string option; [@option] [@drop_default]
  language : string option; [@option] [@drop_default]
  state : phase;
  exit_code : int option; [@key "exitCode"] [@option] [@drop_default]
  stop : int option; [@option] [@drop_default]
  reason : string option; [@option] [@drop_default]
  description : string option; [@option] [@drop_default]
  thread : int option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  line : int option; [@option] [@drop_default]
  column : int option; [@option] [@drop_default]
  code : string option; [@option] [@drop_default]
  frames : shown_frame list option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type listed = { session : int; name : string; language : string; state : phase; adapter : string } [@@deriving to_json, jsonschema]
type sessions = { sessions : listed list } [@@deriving to_json, jsonschema]

(** Whether a language's adapter can start, or how it would come. *)
type availability = Usable [@name "ready"] | Fetching [@name "installing"] | Broken [@name "failed"] | Lacking [@name "missing"] | Obtainable [@name "installable"]
[@@deriving to_json, jsonschema] [@@compact_variants]

type adapter = {
  language : string;
  state : availability;
  adapter : string option; [@option] [@drop_default]
  error : Derived.Foreign.t option; [@option] [@drop_default]
  needs : string option; [@option] [@drop_default]
  install : string option; [@option] [@drop_default]
  source : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type adapters = { adapters : adapter list } [@@deriving to_json, jsonschema]

(** Whether a breakpoint landed in a running session. *)
type landing = Landed [@name "bound"] | Missed [@name "unbound"] | Waiting [@name "pending"] [@@deriving to_json, jsonschema] [@@compact_variants]

type listed_breakpoint = {
  path : string;
  line : int;
  condition : string option; [@option] [@drop_default]
  log_message : string option; [@key "logMessage"] [@option] [@drop_default]
  state : landing;
  placed_line : int option; [@key "placedLine"] [@option] [@drop_default]
  reason : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type breakpoints = { breakpoints : listed_breakpoint list } [@@deriving to_json, jsonschema]

(** A scope as the adapter answers it, and as a client reads it. *)
type scope_given = {
  name : string option; [@option]
  variables_reference : int option; [@key "variablesReference"] [@option]
  expensive : bool option; [@option]
}
[@@deriving of_json]

type scopes_given = { scopes : scope_given Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]
type scope = { name : string; reference : int; expensive : bool } [@@deriving to_json]
type scopes = { scopes : scope list } [@@deriving to_json]

(** A variable as the adapter answers it, and as a client reads it. *)
type variable_given = {
  name : string option; [@option]
  value : string option; [@option]
  type_ : string option; [@key "type"] [@option]
  variables_reference : int option; [@key "variablesReference"] [@option]
}
[@@deriving of_json]

type variables_given = { variables : variable_given Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]
type variable = { name : string; value : string; type_ : string; [@key "type"] reference : int option [@option] [@drop_default] } [@@deriving to_json]
type variables = { variables : variable list } [@@deriving to_json]

(** What evaluate answers, as the adapter says it and as a client reads it. *)
type result_given = {
  result : string option; [@option]
  type_ : string option; [@key "type"] [@option]
  variables_reference : int option; [@key "variablesReference"] [@option]
}
[@@deriving of_json]

type outcome = { result : string; type_ : string; [@key "type"] reference : int option [@option] [@drop_default] } [@@deriving to_json]
type in_frame = { frame_id : int [@key "frameId"] } [@@deriving to_json]
type under = { variables_reference : int [@key "variablesReference"] } [@@deriving to_json]
type asked = { expression : string; context : string; frame_id : int option [@key "frameId"] [@option] [@drop_default] } [@@deriving to_json]
type printed = { category : string; text : string } [@@deriving to_json, jsonschema]
type console = { lines : printed list } [@@deriving to_json, jsonschema]

(** What a failed call names. *)
type unsupported_command = { language : string; command : string } [@@deriving to_json]

type unattachable = { language : string; port : int option; [@option] [@drop_default] pid : int option [@option] [@drop_default] } [@@deriving to_json]
type missing = { language : string; needs : string; install : string } [@@deriving to_json]

type cause = {
  program : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
  step : string option; [@option] [@drop_default]
  exit_code : int option; [@key "exitCode"] [@option] [@drop_default]
  expected : string option; [@option] [@drop_default]
  found : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type install_failed = { language : string; cause : cause } [@@deriving to_json]
type unstartable = { program : string; report : string } [@@deriving to_json]
type tailed_failure = { tail : string option } [@@deriving to_json]
type unreachable = { port : int; report : string } [@@deriving to_json]
type refused = { command : string; message : string } [@@deriving to_json]
type silent = { command : string; seconds : float } [@@deriving to_json]

let debug () =
  Sys.set_signal Sys.sigpipe (Sys.Signal_handle ignore);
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
  let chosen session =
    Option.fold
      ~none:
        (Option.to_result ~none:(`Debug No_session)
           (Option.fold ~none:(List.nth_opt (List.rev !sessions) 0) ~some:Option.some
              (List.find_opt
                 (fun session -> match Debug_session.state session with Ended _ -> false | Starting | Running | Stopped _ -> true)
                 (List.rev !sessions))))
      ~some:(fun (Derived.Number.Number id) ->
        Option.to_result ~none:(`Debug (Unknown_session id)) (List.find_opt (fun (session : Debug_session.t) -> session.order.id = id) !sessions))
      session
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
        { Tool.code = "unknown_language"; id = Tool.Named language; text = "No debug adapter for " ^ language ^ "; use node, python, ocaml or native" }
    | `Adapter (Unguessable command) ->
        { Tool.code = "language_unguessable"; id = Tool.Named command; text = "Cannot tell the language of " ^ command ^ "; pass language" }
    | `Adapter Empty_command -> { Tool.code = "empty_command"; id = Tool.Nothing; text = "Empty command" }
    | `Adapter (Command_unsupported { language; command }) ->
        {
          Tool.code = "command_unsupported";
          id = Tool.Described (unsupported_command_to_json { language = Debug_adapter.name language; command });
          text = Printf.sprintf "The %s adapter cannot run %s; pass program instead" (Debug_adapter.name language) command;
        }
    | `Adapter (Attach_unsupported { language; process }) ->
        let port, pid = match process with Debug_adapter.Port port -> (Some port, None) | Pid pid -> (None, Some pid) in
        {
          Tool.code = "attach_unsupported";
          id = Tool.Described (unattachable_to_json { language = Debug_adapter.name language; port; pid });
          text = Printf.sprintf "The %s adapter cannot attach this way" (Debug_adapter.name language);
        }
    | `Debug No_session -> { Tool.code = "no_session"; id = Tool.Nothing; text = "No debug session; start one with debug_launch" }
    | `Debug (Unknown_session id) -> Tool.unknown "session" (`Numbered id)
    | `Debug No_target -> { Tool.code = "missing_program"; id = Tool.Nothing; text = "Pass program or command" }
    | `Debug Both_targets -> { Tool.code = "program_and_command"; id = Tool.Nothing; text = "Pass program or command, not both" }
    | `Debug No_process -> { Tool.code = "missing_port_or_pid"; id = Tool.Nothing; text = "Pass port or pid" }
    | `Debug (Bad_lines given) ->
        { Tool.code = "invalid_lines"; id = Tool.Described (Derived.Foreign.to_json given); text = "lines must be line numbers or {line, condition?, logMessage?}" }
    | `Debug (Adapter_missing { language; needs; install }) ->
        {
          Tool.code = "adapter_missing";
          id = Tool.Described (missing_to_json { language = Debug_adapter.name language; needs; install });
          text = Printf.sprintf "No %s debug adapter: %s is missing; install it with: %s" (Debug_adapter.name language) needs install;
        }
    | `Debug (Adapter_installing language) ->
        {
          Tool.code = "adapter_installing";
          id = Tool.Named (Debug_adapter.name language);
          text = Printf.sprintf "The %s debug adapter is being installed; try again shortly" (Debug_adapter.name language);
        }
    | `Debug (Adapter_install_failed { language; error }) ->
        let nothing = { program = None; report = None; step = None; exit_code = None; expected = None; found = None } in
        let cause, text =
          match error with
          | Debug_adapter.Unrunnable { program; report } -> ({ nothing with program = Some program; report = Some report }, program ^ ": " ^ report)
          | Failed { step; code } -> ({ nothing with step = Some step; exit_code = Some code }, Printf.sprintf "%s exited with %d" step code)
          | Mismatched { expected; found } -> ({ nothing with expected = Some expected; found = Some found }, "checksum mismatch")
        in
        {
          Tool.code = "adapter_install_failed";
          id = Tool.Described (install_failed_to_json { language = Debug_adapter.name language; cause });
          text = Printf.sprintf "Installing the %s debug adapter failed: %s" (Debug_adapter.name language) text;
        }
    | `Debug (Evaluate_unsupported language) ->
        {
          Tool.code = "evaluate_unsupported";
          id = Tool.Named (Debug_adapter.name language);
          text = Printf.sprintf "The %s debug adapter cannot evaluate expressions; read debug_variables instead" (Debug_adapter.name language);
        }
    | `Session (Debug_session.Unstartable { program; report }) ->
        { Tool.code = "adapter_unstartable"; id = Tool.Described (unstartable_to_json { program; report }); text = "Cannot start " ^ program ^ ": " ^ report }
    | `Session (Unannounced { tail }) -> { Tool.code = "adapter_unannounced"; id = Tool.Described (tailed_failure_to_json { tail }); text = "The debug adapter printed no port" }
    | `Session (Unreachable { port; report }) ->
        { Tool.code = "adapter_unreachable"; id = Tool.Described (unreachable_to_json { port; report }); text = "Cannot reach the debug adapter: " ^ report }
    | `Session (Lost { tail }) ->
        {
          Tool.code = "adapter_exited";
          id = Tool.Described (tailed_failure_to_json { tail });
          text = "The debug adapter went away" ^ Option.fold ~none:"" ~some:(fun line -> ": " ^ line) tail;
        }
    | `Session Not_stopped -> { Tool.code = "not_stopped"; id = Tool.Nothing; text = "The program is not stopped" }
    | `Session Not_running -> { Tool.code = "not_running"; id = Tool.Nothing; text = "The program is not running" }
    | `Session No_threads -> { Tool.code = "no_threads"; id = Tool.Nothing; text = "The program has no threads to pause" }
    | `Wire Debug_wire.Closed -> { Tool.code = "adapter_closed"; id = Tool.Nothing; text = "The debug adapter closed the connection" }
    | `Wire (Refused { command; message }) -> { Tool.code = "adapter_refused"; id = Tool.Described (refused_to_json { command; message }); text = command ^ ": " ^ message }
    | `Wire (Silent { command; seconds }) ->
        {
          Tool.code = "adapter_timeout";
          id = Tool.Described (silent_to_json { command; seconds });
          text = Printf.sprintf "The debug adapter did not answer %s in %.0f s" command seconds;
        }
  in
  let reading (session : Debug_session.t) =
    let known state =
      {
        session = Some session.order.id;
        name = Some session.order.name;
        language = Some (Debug_adapter.name (Debug_adapter.language session.order.ready));
        state;
        exit_code = None;
        stop = None;
        reason = None;
        description = None;
        thread = None;
        path = None;
        line = None;
        column = None;
        code = None;
        frames = None;
      }
    in
    match Debug_session.state session with
    | Starting -> known Launching
    | Running -> known Executing
    | Ended { exit } -> { (known Finished) with exit_code = exit }
    | Stopped { pause; stop; _ } ->
        let frames = Result.fold ~ok:snd ~error:(fun _ -> []) (Debug_session.frames session) in
        let place (frame : Debug_session.frame) = Option.fold ~none:frame.source ~some:relative frame.path in
        let top = List.nth_opt frames 0 in
        {
          (known Paused) with
          stop = Some stop;
          reason = Some pause.reason;
          description = pause.text;
          thread = Some pause.thread;
          path = Option.map place top;
          line = Option.map (fun (frame : Debug_session.frame) -> frame.line) top;
          column = Option.map (fun (frame : Debug_session.frame) -> frame.column) top;
          code =
            Option.map String.trim
              (Option.bind top (fun (frame : Debug_session.frame) ->
                   Option.bind frame.path (fun path ->
                       match In_channel.with_open_bin path In_channel.input_all with
                       | exception Sys_error _ -> None
                       | text -> List.nth_opt (String.split_on_char '\n' text) (frame.line - 1))));
          frames =
            Some
              (List.map
                 (fun (frame : Debug_session.frame) -> { id = frame.id; name = frame.name; path = place frame; line = frame.line; column = frame.column })
                 frames);
        }
  in
  let listing paths =
    let live = List.filter (fun session -> match Debug_session.state session with Ended _ -> false | Starting | Running | Stopped _ -> true) !sessions in
    {
      breakpoints =
        List.concat_map
          (fun (path, lines) ->
            let marks = List.concat_map (fun session -> Debug_session.marks session (absolute path)) live in
            List.mapi
              (fun index (breakpoint : Debug_session.breakpoint) ->
                let answers = List.filter_map (fun marks -> List.nth_opt marks index) marks in
                let state, placed_line, reason =
                  match
                    ( List.find_opt (fun (mark : Debug_session.mark) -> mark.verdict = Bound) answers,
                      List.find_opt (fun (mark : Debug_session.mark) -> mark.verdict = Unbound) answers )
                  with
                  | Some mark, _ -> (Landed, mark.placed, None)
                  | None, Some mark -> (Missed, None, mark.reason)
                  | None, None -> (Waiting, None, None)
                in
                { path; line = breakpoint.line; condition = breakpoint.condition; log_message = breakpoint.message; state; placed_line; reason })
              lines)
          (List.filter (fun (path, _) -> List.mem path paths || paths = []) !breakpoints);
    }
  in
  let started (order : Debug_session.order) =
    Result.map
      (fun session ->
        sessions :=
          if List.exists (fun (known : Debug_session.t) -> known.order.id = order.id) !sessions then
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
  let stepped command ~seconds session =
    Result.bind (chosen session) (fun session ->
        Result.map
          (fun () ->
            Debug_session.settle session ~seconds;
            reading session)
          (Debug_session.resume session command))
  in
  let one_session = { Derived.schema = chosen_jsonschema; of_json = chosen_of_json } in
  let state_of session = match Debug_session.state session with Starting -> Launching | Running -> Executing | Stopped _ -> Paused | Ended _ -> Finished in
  [
    Tool.typed ~name:"debug_launch"
      ~about:
        "Start a program under the debugger and return its session. Node/TypeScript runs on js-debug, Python on debugpy, OCaml \
         bytecode on earlybird, C/C++/Rust/Swift on lldb-dap. Breakpoints set before are applied first."
      Changes { schema = launched_jsonschema; of_json = launched_of_json } reading_to_json
      (fun { name; language; program; command; args; cwd; stop_on_entry } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* target =
             match (program, command) with
             | Some program, None ->
                 Result.map
                   (fun path ->
                     Debug_adapter.Program
                       { path = absolute path; arguments = Option.fold ~none:[] ~some:(fun (Spoken.Spoken words) -> words) args })
                   (Files.inside program)
             | None, Some command -> Ok (Debug_adapter.Command command)
             | None, None -> Error (`Debug No_target)
             | Some _, Some _ -> Error (`Debug Both_targets)
           in
           let* language = Option.fold ~none:(Debug_adapter.guess target) ~some:Debug_adapter.of_name language in
           let* cwd = Option.fold ~none:(Ok root) ~some:(fun cwd -> Result.map absolute (Files.inside cwd)) cwd in
           let entry = Derived.Flag.fold ~on:Debug_adapter.Pause_at_entry ~off:Debug_adapter.Run_from_entry stop_on_entry in
           let name =
             Option.value ~default:(match target with Debug_adapter.Program { path; _ } -> relative path | Command command -> command) name
           in
           opened ~name language (Debug_adapter.Launch { target; cwd; entry })));
    Tool.typed ~name:"debug_attach"
      ~about:"Attach the debugger to a running process: by the port its debugger listens on (node --inspect, debugpy --listen) or by its pid."
      Changes { schema = attached_jsonschema; of_json = attached_of_json } reading_to_json
      (fun ({ language; port; pid; name } : attached) ->
        Result.map_error failure
          (let open Result.Syntax in
           let* language = Debug_adapter.of_name language in
           let* process =
             match (port, pid) with
             | Some (Number port), _ -> Ok (Debug_adapter.Port port)
             | None, Some (Number pid) -> Ok (Debug_adapter.Pid pid)
             | None, None -> Error (`Debug No_process)
           in
           let name =
             Option.value ~default:(match process with Port port -> Printf.sprintf "port %d" port | Pid pid -> Printf.sprintf "pid %d" pid) name
           in
           opened ~name language (Debug_adapter.Attach process)));
    Tool.typed ~name:"debug_sessions" ~answer:sessions_jsonschema ~about:"Debug sessions, newest last, with their state." Reads Derived.nothing sessions_to_json (fun () ->
        Ok
          {
            sessions =
              List.map
                (fun (session : Debug_session.t) ->
                  {
                    session = session.order.id;
                    name = session.order.name;
                    language = Debug_adapter.name (Debug_adapter.language session.order.ready);
                    state = state_of session;
                    adapter = Debug_adapter.described session.order.ready;
                  })
                !sessions;
          });
    Tool.typed ~name:"debug_adapters" ~answer:adapters_jsonschema ~about:"Debug adapters per language: ready, missing (with the install command), installable into TeaIDE's cache, or installing."
      Reads Derived.nothing adapters_to_json (fun () ->
        Ok
          {
            adapters =
              List.map
                (fun language ->
                  let listed state =
                    { language = Debug_adapter.name language; state; adapter = None; error = None; needs = None; install = None; source = None }
                  in
                  match (Mutex.protect installing (fun () -> List.assoc_opt language !installs), Debug_adapter.locate ~root language) with
                  | _, Ready ready -> { (listed Usable) with adapter = Some (Debug_adapter.described ready) }
                  | Some Installing, Absent _ -> listed Fetching
                  | Some (Install_failed error), Absent _ ->
                      { (listed Broken) with error = Some (Derived.Foreign.of_json (Tool.coded (failure (`Debug (Adapter_install_failed { language; error }))))) }
                  | None, Absent (Missing { needs; install }) -> { (listed Lacking) with needs = Some needs; install = Some install }
                  | None, Absent (Fetchable (Download { url; _ })) -> { (listed Obtainable) with source = Some url }
                  | None, Absent (Fetchable (Environment { package; _ })) -> { (listed Obtainable) with source = Some package })
                [ Debug_adapter.Node; Python; Ocaml; Native ];
          });
    Tool.typed ~name:"debug_set_breakpoints"
      ~about:"Replace the breakpoints of a file; an empty list clears them. They apply to running sessions and to every session started later."
      Changes { schema = placing_jsonschema; of_json = placing_of_json } breakpoints_to_json (fun { path; lines } ->
        Result.map_error failure
          (Result.bind (Files.inside path) (fun given ->
               let path = relative (absolute given) in
               match lines with
               | Unreadable given -> Error (`Debug (Bad_lines given))
               | Wanted parsed ->
                   breakpoints := List.remove_assoc path !breakpoints @ (match parsed with [] -> [] | _ -> [ (path, parsed) ]);
                   List.iter (fun session -> Debug_session.replace session (absolute path) parsed) !sessions;
                   Ok (listing [ path ]))));
    Tool.typed ~name:"debug_breakpoints" ~answer:breakpoints_jsonschema
      ~about:"Every breakpoint with its state: bound (with the line it landed on), unbound (with the adapter's reason) or pending until a session runs."
      Reads Derived.nothing breakpoints_to_json (fun () -> Ok (listing []));
    Tool.typed ~name:"debug_continue" ~about:"Resume a stopped program; returns its state once it stops again or ends, or after a moment while it runs." Changes
      one_session reading_to_json (fun { session } -> Result.map_error failure (stepped "continue" ~seconds:1.5 session));
    Tool.typed ~name:"debug_pause" ~about:"Pause a running program." Changes one_session reading_to_json (fun { session } ->
        Result.map_error failure
          (Result.bind (chosen session) (fun session ->
               Result.map
                 (fun () ->
                   Debug_session.settle session ~seconds:3.;
                   reading session)
                 (Debug_session.pause session))));
    Tool.typed ~name:"debug_step_over" ~about:"Run the stopped thread to the next line, stepping over calls." Changes one_session reading_to_json
      (fun { session } -> Result.map_error failure (stepped "next" ~seconds:5. session));
    Tool.typed ~name:"debug_step_in" ~about:"Step into the call on the current line." Changes one_session reading_to_json (fun { session } ->
        Result.map_error failure (stepped "stepIn" ~seconds:5. session));
    Tool.typed ~name:"debug_step_out" ~about:"Run until the current function returns." Changes one_session reading_to_json (fun { session } ->
        Result.map_error failure (stepped "stepOut" ~seconds:5. session));
    Tool.typed ~name:"debug_restart" ~about:"Stop the session's program and start it again the same way, under the same session id." Changes one_session
      reading_to_json (fun { session } ->
        Result.map_error failure
          (Result.bind (chosen session) (fun session ->
               Debug_session.stop session;
               started session.order)));
    Tool.typed ~name:"debug_stop" ~about:"End the session: a launched program is terminated, an attached one is left running." Changes one_session
      reading_to_json (fun { session } ->
        Result.map_error failure
          (Result.map
             (fun session ->
               Debug_session.stop session;
               reading session)
             (chosen session)));
    Tool.typed ~name:"debug_state" ~answer:reading_jsonschema
      ~about:
        "Whether the program runs or is stopped; when stopped, why, the thread, the current file, line and code, and the call stack \
         (frames with ids for debug_scopes and debug_evaluate). {state: idle} before any session."
      Reads one_session reading_to_json (fun { session } ->
        match chosen session with
        | Ok session -> Ok (reading session)
        | Error (`Debug No_session) ->
            Ok
              {
                session = None;
                name = None;
                language = None;
                state = Idle;
                exit_code = None;
                stop = None;
                reason = None;
                description = None;
                thread = None;
                path = None;
                line = None;
                column = None;
                code = None;
                frames = None;
              }
        | Error other -> Error (failure other));
    Tool.typed ~name:"debug_scopes" ~about:"The variable scopes of a frame of the stopped program (locals, globals…), each with a reference for debug_variables."
      Reads { schema = framed_jsonschema; of_json = framed_of_json } scopes_to_json (fun { session; frame = Number frame } ->
        Result.map_error failure
          (Result.bind (chosen session) (fun session ->
               Result.map
                 (fun reply ->
                   let ({ scopes = Sifted found } : scopes_given) =
                     Result.value ~default:{ scopes = Sifted [] } (Derived.Foreign.read scopes_given_of_json reply)
                   in
                   ({
                      scopes =
                        List.map
                          (fun ({ name; variables_reference; expensive } : scope_given) ->
                            {
                              name = Option.value ~default:"" name;
                              reference = Option.value ~default:0 variables_reference;
                              expensive = Option.value ~default:false expensive;
                            })
                          found;
                    }
                     : scopes))
                 (Debug_session.ask session ~stopped:`Needed "scopes" (in_frame_to_json { frame_id = frame })))));
    Tool.typed ~name:"debug_variables"
      ~about:"The variables under a reference from debug_scopes, debug_variables or debug_evaluate; a variable with a reference expands." Reads
      { schema = referenced_jsonschema; of_json = referenced_of_json } variables_to_json (fun { session; reference = Number reference } ->
        Result.map_error failure
          (Result.bind (chosen session) (fun session ->
               Result.map
                 (fun reply ->
                   let ({ variables = Sifted found } : variables_given) =
                     Result.value ~default:{ variables = Sifted [] } (Derived.Foreign.read variables_given_of_json reply)
                   in
                   ({
                      variables =
                        List.filteri
                          (fun index _ -> index < 300)
                          (List.map
                             (fun ({ name; value; type_; variables_reference } : variable_given) ->
                               {
                                 name = Option.value ~default:"" name;
                                 value = Option.value ~default:"" value;
                                 type_ = Option.value ~default:"" type_;
                                 reference = Option.bind variables_reference (fun reference -> if reference > 0 then Some reference else None);
                               })
                             found);
                    }
                     : variables))
                 (Debug_session.ask session ~stopped:`Optional "variables" (under_to_json { variables_reference = reference })))));
    Tool.typed ~name:"debug_evaluate" ~about:"Evaluate an expression in a frame of the stopped program (the top frame by default), or globally while it runs."
      Changes { schema = evaluated_jsonschema; of_json = evaluated_of_json } outcome_to_json (fun { session; frame; expression } ->
        Result.map_error failure
          (Result.bind
             (Result.bind (chosen session) (fun (session : Debug_session.t) ->
                  match session.order.ready with
                  | Debug_adapter.Earlybird _ -> Error (`Debug (Evaluate_unsupported Debug_adapter.Ocaml))
                  | Js_debug _ | Debugpy _ | Lldb _ -> Ok session))
             (fun session ->
               let frame =
                 Option.fold
                   ~none:
                     (Result.fold ~error:(fun _ -> None)
                        ~ok:(fun (_, frames) -> Option.map (fun (frame : Debug_session.frame) -> frame.id) (List.nth_opt frames 0))
                        (Debug_session.frames session))
                   ~some:(fun (Derived.Number.Number frame) -> Some frame)
                   frame
               in
               Result.map
                 (fun reply ->
                   let ({ result; type_; variables_reference } : result_given) =
                     Result.value ~default:{ result = None; type_ = None; variables_reference = None } (Derived.Foreign.read result_given_of_json reply)
                   in
                   {
                     result = Option.value ~default:"" result;
                     type_ = Option.value ~default:"" type_;
                     reference = Option.bind variables_reference (fun reference -> if reference > 0 then Some reference else None);
                   })
                 (Debug_session.ask session
                    ~stopped:(Option.fold ~none:`Optional ~some:(fun _ -> `Needed) frame)
                    "evaluate"
                    (asked_to_json { expression; context = "repl"; frame_id = frame })))));
    Tool.typed ~name:"debug_output" ~answer:console_jsonschema ~about:"The debug console: what the program printed (stdout, stderr) and the adapter's messages, newest last." Reads
      { schema = tailed_jsonschema; of_json = tailed_of_json } console_to_json (fun { session; tail } ->
        Result.map_error failure
          (Result.map
             (fun session ->
               {
                 lines =
                   List.map
                     (fun ({ category; text } : Debug_session.line) -> { category; text })
                     (Debug_session.output session (Derived.Number.value ~default:200 tail));
               })
             (chosen session)));
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("debug", debug) ]
