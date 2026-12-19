open Jsonkit.Primitives

(** A language family and the debug adapter that serves it. *)
type t = Node | Python | Ocaml | Native

(** A program and the arguments it is started with. *)
type invocation = { program : string; arguments : string list }

(** How the client reaches an adapter it started: over its stdin and stdout, or on the port it prints. *)
type transport = Stdio | Listening

(** An adapter found on this machine, with what it needs to start. *)
type ready =
  | Js_debug of { node : string; server : string }  (** Microsoft's js-debug in DAP server mode: [node dapDebugServer.js]. *)
  | Debugpy of { adapter : string; python : string }  (** The Python that runs debugpy's adapter, and the one that runs the program. *)
  | Earlybird of string
  | Lldb of string

(** What TeaIDE installs into its cache by itself. *)
type fetch =
  | Download of { url : string; sha256 : string; folder : string }  (** A release archive unpacked into the folder. *)
  | Environment of { python : string; package : string; folder : string }  (** A virtual environment holding the package. *)

(** Why a language has no adapter yet. *)
type absence =
  | Missing of { needs : string; install : string }  (** A program to install by hand, and a command that installs it. *)
  | Fetchable of fetch

(** Whether a language's adapter can start now. *)
type readiness = Ready of ready | Absent of absence

(** What to debug: a program file with its arguments, or a command line. *)
type target = Program of { path : string; arguments : string list } | Command of string

(** Whether the program pauses before its first line. *)
type entry = Pause_at_entry | Run_from_entry

(** A process to attach to: by the port its debugger listens on, or by its id. *)
type process = Port of int | Pid of int

(** What a session asks the adapter for, with absolute paths. *)
type plan = Launch of { target : target; cwd : string; entry : entry } | Attach of process

(** Why a plan does not fit an adapter. *)
type error =
  | Unknown_language of string
  | Unguessable of string  (** Neither the program nor the command tells the language. *)
  | Empty_command
  | Command_unsupported of { language : t; command : string }
  | Attach_unsupported of { language : t; process : process }

(** Why an install into the cache failed. *)
type fetch_error =
  | Unrunnable of { program : string; report : string }  (** The program did not start; the system's report. *)
  | Failed of { step : string; code : int }  (** A step exited with this code. *)
  | Mismatched of { expected : string; found : string }  (** The download's SHA-256 is not the pinned one. *)

let js_debug = "1.140.0"

let name = function Node -> "node" | Python -> "python" | Ocaml -> "ocaml" | Native -> "native"

let of_name text =
  match String.lowercase_ascii (String.trim text) with
  | "node" | "javascript" | "typescript" | "js" | "ts" -> Ok Node
  | "python" | "py" -> Ok Python
  | "ocaml" -> Ok Ocaml
  | "native" | "c" | "cpp" | "c++" | "rust" | "swift" | "lldb" -> Ok Native
  | _ -> Error (`Adapter (Unknown_language text))

let words command =
  let buffer = Buffer.create 16 in
  let flushed words =
    if Buffer.length buffer = 0 then words
    else
      let word = Buffer.contents buffer in
      Buffer.clear buffer;
      word :: words
  in
  let rec split at quote words =
    if at = String.length command then List.rev (flushed words)
    else
      match (command.[at], quote) with
      | ('"' | '\''), None -> split (at + 1) (Some command.[at]) words
      | c, Some open_quote when c = open_quote -> split (at + 1) None words
      | (' ' | '\t'), None -> split (at + 1) None (flushed words)
      | c, _ ->
          Buffer.add_char buffer c;
          split (at + 1) quote words
  in
  split 0 None []

let guess target =
  let pythonic word = String.starts_with ~prefix:"python" (Filename.basename word) in
  match target with
  | Program { path; _ } -> (
      match String.lowercase_ascii (Filename.extension path) with
      | ".js" | ".mjs" | ".cjs" | ".ts" | ".mts" | ".cts" | ".jsx" | ".tsx" -> Ok Node
      | ".py" -> Ok Python
      | ".bc" | ".byte" -> Ok Ocaml
      | _ -> Ok Native)
  | Command command -> (
      match words command with
      | first :: _ when List.mem (Filename.basename first) [ "node"; "npm"; "npx"; "pnpm"; "yarn"; "tsx"; "ts-node"; "next" ] -> Ok Node
      | first :: _ when pythonic first -> Ok Python
      | _ -> Error (`Adapter (Unguessable command)))

let locate =
  let importing = Hashtbl.create 4 in
  fun ~root language ->
    let debugpy = "1.8.22" in
    let missing needs install = Absent (Missing { needs; install }) in
    let executable path = match Unix.access path [ Unix.X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None in
    let located program =
      List.find_map (fun directory -> executable (Filename.concat directory program)) (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
    in
    let cache =
      let home = Option.value ~default:"/tmp" (Sys.getenv_opt "HOME") in
      match (Sys.getenv_opt "TEAIDE_CACHE", Sys.getenv_opt "XDG_CACHE_HOME") with
      | Some folder, _ -> folder
      | None, Some folder -> Filename.concat folder "teaide"
      | None, None when Sys.file_exists (Filename.concat home "Library/Caches") -> Filename.concat home "Library/Caches/teaide"
      | None, None -> Filename.concat home ".cache/teaide"
    in
    let succeeds program arguments =
      match
        let null = Unix.openfile "/dev/null" [ Unix.O_RDWR; Unix.O_CLOEXEC ] 0 in
        let pid = Unix.create_process program (Array.of_list (program :: arguments)) null null null in
        Unix.close null;
        let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
        reap ()
      with
      | Unix.WEXITED 0 -> Some ()
      | Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> None
      | exception Unix.Unix_error _ -> None
    in
    match language with
    | Node ->
        Option.fold ~none:(missing "node" "brew install node")
          ~some:(fun node ->
            let folder = Filename.concat cache ("js-debug-" ^ js_debug) in
            let cached = List.fold_left Filename.concat folder [ "js-debug"; "src"; "dapDebugServer.js" ] in
            Option.fold
              ~none:
                (Absent
                   (Fetchable
                      (Download
                         {
                           url =
                             Printf.sprintf "https://github.com/microsoft/vscode-js-debug/releases/download/v%s/js-debug-dap-v%s.tar.gz" js_debug
                               js_debug;
                           sha256 = "27dab92937ec1ab35821ae955aac867544fe06a1b6307229049f2d789af10968";
                           folder;
                         })))
              ~some:(fun server -> Ready (Js_debug { node; server }))
              (List.find_opt Sys.file_exists (Option.to_list (Sys.getenv_opt "TEAIDE_JS_DEBUG") @ [ cached ])))
          (located "node")
    | Python ->
        Option.fold ~none:(missing "python3" "brew install python")
          ~some:(fun python ->
            let folder = Filename.concat cache ("debugpy-" ^ debugpy) in
            let imports candidate =
              match Hashtbl.find_opt importing candidate with
              | Some known -> known
              | None ->
                  let known = Option.map (fun () -> candidate) (succeeds candidate [ "-c"; "import debugpy" ]) in
                  Hashtbl.replace importing candidate known;
                  known
            in
            Option.fold
              ~none:(Absent (Fetchable (Environment { python; package = "debugpy==" ^ debugpy; folder })))
              ~some:(fun adapter -> Ready (Debugpy { adapter; python }))
              (List.find_map Fun.id
                 [ imports python; executable (List.fold_left Filename.concat folder [ "bin"; "python" ]) ]))
          (List.find_map Fun.id
             (List.map executable [ Filename.concat root ".venv/bin/python"; Filename.concat root "venv/bin/python" ]
             @ [ located "python3"; located "python" ]))
    | Ocaml ->
        Option.fold ~none:(missing "ocamlearlybird" "opam install earlybird") ~some:(fun found -> Ready (Earlybird found)) (located "ocamlearlybird")
    | Native ->
        Option.fold ~none:(missing "lldb-dap" "xcode-select --install")
          ~some:(fun found -> Ready (Lldb found))
          (List.find_map Fun.id
             (located "lldb-dap"
             :: List.map executable
                  [
                    "/Library/Developer/CommandLineTools/usr/bin/lldb-dap";
                    "/Applications/Xcode.app/Contents/Developer/usr/bin/lldb-dap";
                    "/opt/homebrew/opt/llvm/bin/lldb-dap";
                  ]))

let install fetch =
  let step label program arguments =
    match
      let null = Unix.openfile "/dev/null" [ Unix.O_RDWR; Unix.O_CLOEXEC ] 0 in
      let reading, writing = Unix.pipe ~cloexec:true () in
      let pid = Unix.create_process program (Array.of_list (program :: arguments)) null writing null in
      Unix.close null;
      Unix.close writing;
      let output = In_channel.input_all (Unix.in_channel_of_descr reading) in
      Unix.close reading;
      let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
      (reap (), output)
    with
    | exception Unix.Unix_error (error, _, _) -> Error (`Fetch (Unrunnable { program; report = Unix.error_message error }))
    | Unix.WEXITED 0, output -> Ok output
    | ((Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _) as ended), _ -> Error (`Fetch (Failed { step = label; code = Exit_status.code (Exit_status.of_unix ended) }))
  in
  let ( let* ) = Result.bind in
  let into folder build =
    let part = folder ^ ".part" in
    let* _ = step "clean" "/bin/rm" [ "-rf"; part ] in
    let* _ = step "folder" "/bin/mkdir" [ "-p"; Filename.dirname folder ] in
    let* () = build part in
    let* _ = step "rename" "/bin/mv" [ part; folder ] in
    Ok ()
  in
  match fetch with
  | Download { url; sha256; folder } ->
      into folder (fun part ->
          let archive = part ^ ".tar.gz" in
          let* _ = step "folder" "/bin/mkdir" [ "-p"; part ] in
          let* _ = step "download" "/usr/bin/curl" [ "-fsSL"; "--retry"; "2"; "--max-time"; "600"; "-o"; archive; url ] in
          let* sum = step "checksum" "/usr/bin/shasum" [ "-a"; "256"; archive ] in
          let found = List.hd (String.split_on_char ' ' (String.trim sum)) in
          let* () = if found = sha256 then Ok () else Error (`Fetch (Mismatched { expected = sha256; found })) in
          let* _ = step "unpack" "/usr/bin/tar" [ "-xzf"; archive; "-C"; part ] in
          let* _ = step "clean" "/bin/rm" [ "-f"; archive ] in
          Ok ())
  | Environment { python; package; folder } ->
      into folder (fun part ->
          let* _ = step "environment" python [ "-m"; "venv"; part ] in
          let* _ =
            step "install" (List.fold_left Filename.concat part [ "bin"; "python" ])
              [ "-m"; "pip"; "install"; "--disable-pip-version-check"; "--quiet"; package ]
          in
          Ok ())

let invocation = function
  | Js_debug { node; server } -> ({ program = node; arguments = [ server; "0"; "127.0.0.1" ] }, Listening)
  | Debugpy { adapter; _ } -> ({ program = adapter; arguments = [ "-m"; "debugpy.adapter" ] }, Stdio)
  | Earlybird program -> ({ program; arguments = [ "debug" ] }, Stdio)
  | Lldb program -> ({ program; arguments = [] }, Stdio)

let identifier = function Js_debug _ -> "pwa-node" | Debugpy _ -> "python" | Earlybird _ -> "ocaml.earlybird" | Lldb _ -> "lldb-dap"

let language = function Js_debug _ -> Node | Debugpy _ -> Python | Earlybird _ -> Ocaml | Lldb _ -> Native

let described = function
  | Js_debug { server; _ } -> "js-debug " ^ js_debug ^ " (" ^ server ^ ")"
  | Debugpy { adapter; python } -> "debugpy (" ^ adapter ^ "), program on " ^ python
  | Earlybird program | Lldb program -> program

(** How js-debug launches a program. *)
type js_launch = {
  kind : string; [@key "type"]
  request : string;
  name : string;
  program : string option; [@option] [@drop_default]
  args : string list option; [@option] [@drop_default]
  runtime_executable : string option; [@key "runtimeExecutable"] [@option] [@drop_default]
  runtime_args : string list option; [@key "runtimeArgs"] [@option] [@drop_default]
  cwd : string;
  console : string;
  output_capture : string; [@key "outputCapture"]
  stop_on_entry : bool; [@key "stopOnEntry"]
  skip_files : string list; [@key "skipFiles"]
  workspace_folder : string; [@key "__workspaceFolder"]
}
[@@deriving to_json]

(** How js-debug attaches to a process. *)
type js_attach = {
  kind : string; [@key "type"]
  request : string;
  name : string;
  port : int option; [@option] [@drop_default]
  address : string option; [@option] [@drop_default]
  process_id : string option; [@key "processId"] [@option] [@drop_default]
  cwd : string;
  continue_on_attach : bool; [@key "continueOnAttach"]
  skip_files : string list; [@key "skipFiles"]
  workspace_folder : string; [@key "__workspaceFolder"]
}
[@@deriving to_json]

(** How debugpy launches a program or a module. *)
type py_launch = {
  kind : string; [@key "type"]
  request : string;
  name : string;
  program : string option; [@option] [@drop_default]
  modname : string option; [@key "module"] [@option] [@drop_default]
  args : string list;
  cwd : string;
  python : string;
  console : string;
  redirect_output : bool; [@key "redirectOutput"]
  just_my_code : bool; [@key "justMyCode"]
  stop_on_entry : bool; [@key "stopOnEntry"]
}
[@@deriving to_json]

(** Where debugpy finds a process that listens. *)
type endpoint = { host : string; port : int } [@@deriving to_json]

(** How debugpy attaches to a process. *)
type py_attach = {
  kind : string; [@key "type"]
  request : string;
  name : string;
  connect : endpoint option; [@option] [@drop_default]
  process_id : int option; [@key "processId"] [@option] [@drop_default]
  just_my_code : bool; [@key "justMyCode"]
}
[@@deriving to_json]

(** How earlybird and lldb-dap launch a program; they name its arguments differently. *)
type native_launch = {
  kind : string; [@key "type"]
  request : string;
  name : string;
  program : string;
  arguments : string list option; [@option] [@drop_default]
  args : string list option; [@option] [@drop_default]
  cwd : string;
  stop_on_entry : bool; [@key "stopOnEntry"]
}
[@@deriving to_json]

(** How lldb-dap attaches to a process. *)
type native_attach = { kind : string; [@key "type"] request : string; name : string; pid : int } [@@deriving to_json]

let configuration ~root ~name ready plan =
  let paused entry = match entry with Pause_at_entry -> true | Run_from_entry -> false in
  let kind = identifier ready in
  let split cwd command =
    match words command with
    | [] -> Error (`Adapter Empty_command)
    | first :: rest -> Ok ((if String.contains first '/' && Filename.is_relative first then Filename.concat cwd first else first), rest)
  in
  let unsupported command = Error (`Adapter (Command_unsupported { language = language ready; command })) in
  let unattachable process = Error (`Adapter (Attach_unsupported { language = language ready; process })) in
  let skip_files = [ "<node_internals>/**" ] in
  match (ready, plan) with
  | Js_debug _, Launch { target; cwd; entry } ->
      Result.map
        (fun (program, args, runtime_executable, runtime_args) ->
          js_launch_to_json
            {
              kind;
              request = "launch";
              name;
              program;
              args;
              runtime_executable;
              runtime_args;
              cwd;
              console = "internalConsole";
              output_capture = "std";
              stop_on_entry = paused entry;
              skip_files;
              workspace_folder = root;
            })
        (match target with
        | Program { path; arguments } -> Ok (Some path, Some arguments, None, None)
        | Command command -> Result.map (fun (first, rest) -> (None, None, Some first, Some rest)) (split cwd command))
  | Js_debug _, Attach process ->
      let port, address, process_id =
        match process with Port port -> (Some port, Some "127.0.0.1", None) | Pid pid -> (None, None, Some (string_of_int pid))
      in
      Ok
        (js_attach_to_json
           { kind; request = "attach"; name; port; address; process_id; cwd = root; continue_on_attach = true; skip_files; workspace_folder = root })
  | Debugpy { python; _ }, Launch { target; cwd; entry } ->
      Result.map
        (fun (program, modname, args) ->
          py_launch_to_json
            {
              kind;
              request = "launch";
              name;
              program;
              modname;
              args;
              cwd;
              python;
              console = "internalConsole";
              redirect_output = true;
              just_my_code = true;
              stop_on_entry = paused entry;
            })
        (match target with
        | Program { path; arguments } -> Ok (Some path, None, arguments)
        | Command command -> (
            Result.bind (split cwd command) (fun (first, rest) ->
                match rest with
                | "-m" :: modname :: arguments when String.starts_with ~prefix:"python" (Filename.basename first) -> Ok (None, Some modname, arguments)
                | file :: arguments when String.starts_with ~prefix:"python" (Filename.basename first) ->
                    Ok (Some (if Filename.is_relative file then Filename.concat cwd file else file), None, arguments)
                | _ -> unsupported command)))
  | Debugpy _, Attach process ->
      let connect, process_id = match process with Port port -> (Some { host = "127.0.0.1"; port }, None) | Pid pid -> (None, Some pid) in
      Ok (py_attach_to_json { kind; request = "attach"; name; connect; process_id; just_my_code = true })
  | (Earlybird _ | Lldb _), Launch { target; cwd; entry } ->
      Result.map
        (fun (program, given) ->
          let arguments, args = match ready with Earlybird _ -> (Some given, None) | Js_debug _ | Debugpy _ | Lldb _ -> (None, Some given) in
          native_launch_to_json { kind; request = "launch"; name; program; arguments; args; cwd; stop_on_entry = paused entry })
        (match target with Program { path; arguments } -> Ok (path, arguments) | Command command -> split cwd command)
  | Lldb _, Attach (Pid pid) -> Ok (native_attach_to_json { kind; request = "attach"; name; pid })
  | (Earlybird _ | Lldb _), Attach process -> unattachable process
