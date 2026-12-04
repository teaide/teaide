(** A task the project declares: how the person calls it, the shell command, and the file it came from. *)
type task = { label : string; command : string; source : string }

(** Why a terminal call failed. *)
type error =
  | Empty_command
  | Unknown_task of string
  | Empty_name
  | Invalid_port of Yojson.Safe.t
  | Unknown_process of string
  | Already_running of string
  | Not_running of string
  | Unknown_session of string
  | Session_ended of string
  | Unknown_directory of string
  | Stream_unavailable of Unix.error

let utf8 raw =
  let text = Buffer.create (String.length raw) in
  let rec decode i =
    if i < String.length raw then (
      let decoded = String.get_utf_8_uchar raw i in
      Buffer.add_utf_8_uchar text (Uchar.utf_decode_uchar decoded);
      decode (i + Uchar.utf_decode_length decoded))
  in
  decode 0;
  Buffer.contents text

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
        let program, arguments = Toolchain.wrapped ~root "/bin/sh" [ "-c"; command ] in
        Unix.execvp program (Array.of_list (program :: arguments))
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
      let code, timed_out =
        match ending with `Timed_out -> (124, `Assoc [ ("seconds", `Int seconds) ]) | `Finished -> (Session.exit_code status, `Null)
      in
      `Assoc
        [
          ("exitCode", `Int code);
          ("output", `String (utf8 (Buffer.contents output)));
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

let terminal_env = [ ("TERM", "xterm-256color"); ("COLORTERM", "truecolor"); ("TERM_PROGRAM", "TeaIDE") ]

(** A line a process printed, without terminal control sequences, in valid UTF-8. *)
module Line : sig
  type t

  val of_raw : string -> t
  val to_string : t -> string
  val address : t -> string option
end = struct
  type t = string

  let of_raw raw =
    let rec ending j = if j > 0 && raw.[j - 1] = '\r' then ending (j - 1) else j in
    let n = ending (String.length raw) in
    let plain = Buffer.create n in
    let rec control i = if i >= n then n else match raw.[i] with '\x40' .. '\x7e' -> i + 1 | _ -> control (i + 1) in
    let rec command i =
      if i >= n then n
      else match raw.[i] with '\x07' -> i + 1 | '\x1b' when i + 1 < n && raw.[i + 1] = '\\' -> i + 2 | _ -> command (i + 1)
    in
    let rec walk i =
      if i < n then
        match raw.[i] with
        | '\x1b' when i + 1 < n && raw.[i + 1] = '[' -> walk (control (i + 2))
        | '\x1b' when i + 1 < n && raw.[i + 1] = ']' -> walk (command (i + 2))
        | '\x1b' -> walk (i + 2)
        | '\r' ->
            Buffer.clear plain;
            walk (i + 1)
        | '\t' ->
            Buffer.add_char plain '\t';
            walk (i + 1)
        | '\x00' .. '\x1f' | '\x7f' -> walk (i + 1)
        | c ->
            Buffer.add_char plain c;
            walk (i + 1)
    in
    walk 0;
    utf8 (Buffer.contents plain)

  let to_string t = t

  let address t =
    let after prefix text =
      if String.starts_with ~prefix text then Some (String.sub text (String.length prefix) (String.length text - String.length prefix))
      else None
    in
    let rec trimmed token =
      let n = String.length token in
      if n = 0 then token
      else if String.contains "(<\"'" token.[0] then trimmed (String.sub token 1 (n - 1))
      else if String.contains ")>\"'.,;" token.[n - 1] then trimmed (String.sub token 0 (n - 1))
      else token
    in
    let located scheme rest =
      List.find_map
        (fun (host, shown) ->
          Option.bind (after (host ^ ":") rest) (fun tail ->
              let rec digits i = if i < String.length tail && tail.[i] >= '0' && tail.[i] <= '9' then digits (i + 1) else i in
              let port = digits 0 in
              let path = String.sub tail port (String.length tail - port) in
              match (port, path) with
              | 0, _ -> None
              | _, "" -> Some (Printf.sprintf "%s://%s:%s/" scheme shown (String.sub tail 0 port))
              | _, _ when String.contains "/?#" path.[0] -> Some (Printf.sprintf "%s://%s:%s%s" scheme shown (String.sub tail 0 port) path)
              | _, _ -> None))
        [ ("localhost", "localhost"); ("127.0.0.1", "127.0.0.1"); ("0.0.0.0", "localhost"); ("[::]", "localhost"); ("[::1]", "localhost") ]
    in
    let rec scan labelled tokens =
      match tokens with
      | [] -> None
      | token :: rest -> (
          let token = trimmed token in
          let found =
            match (List.find_map (fun scheme -> Option.map (fun tail -> (scheme, tail)) (after (scheme ^ "://") token)) [ "http"; "https" ], labelled) with
            | Some (scheme, tail), _ -> located scheme tail
            | None, `Labelled -> located "http" token
            | None, `Unlabelled -> None
          in
          match found with
          | Some _ -> found
          | None -> scan (if String.lowercase_ascii token = "local:" then `Labelled else `Unlabelled) rest)
    in
    scan `Unlabelled (List.filter (fun token -> token <> "") (String.split_on_char ' ' (String.map (function '\t' -> ' ' | c -> c) t)))
end

(** A long-running process the server owns: a named session, on a terminal or a pipe, with the last lines it printed. *)
module Process : sig
  (** What to run: the name a person knows it by, the shell command, and the port it serves on when given. *)
  type order = private { name : string; command : string; port : int option }

  (** How a process stands: running, asked to stop, or ended with its exit code by itself or on request. *)
  type state = Running | Stopping | Exited of int | Failed of int

  type t

  (** One consistent reading of a process; [address] is the local URL it announced, or its port's. *)
  type view = { order : order; session : Session.view; state : state; address : string option }

  val order : Yojson.Safe.t -> (order, [> `Tool of Tool.failure | `Terminal of error ]) result
  val ordered : name:string -> command:string -> (order, [> `Terminal of error ]) result
  val start : ?lines:int -> root:string -> id:string -> Session.device -> order -> (t, [> `Session of Session.error ]) result
  val stop : t -> state
  val view : t -> view
  val tail : t -> int -> string list
  val session : t -> Session.t
end = struct
  type order = { name : string; command : string; port : int option }
  type state = Running | Stopping | Exited of int | Failed of int
  type view = { order : order; session : Session.view; state : state; address : string option }

  type t = {
    order : order;
    session : Session.t;
    lock : Mutex.t;
    pending : Buffer.t;
    mutable heard : string option;  (** The first local URL the process printed. *)
    lines : string Queue.t;
  }

  let ordered ~name ~command =
    match (String.trim name, String.trim command) with
    | "", _ -> Error (`Terminal Empty_name)
    | _, "" -> Error (`Terminal Empty_command)
    | _, _ -> Ok { name; command; port = None }

  let order arguments =
    Result.bind (Tool.argument arguments "name") (fun name ->
        Result.bind (Tool.argument arguments "command") (fun command ->
            Result.bind (ordered ~name ~command) (fun order ->
                match Yojson.Safe.Util.member "port" arguments with
                | `Null -> Ok order
                | `Int port when port > 0 && port < 65536 -> Ok { order with port = Some port }
                | other -> Error (`Terminal (Invalid_port other)))))

  let session t = t.session

  let view t =
    let session = Session.view t.session in
    let heard = Mutex.protect t.lock (fun () -> t.heard) in
    {
      order = t.order;
      session;
      state =
        (match session.state with
        | Session.Running -> Running
        | Session.Ending -> Stopping
        | Session.Ended { code; cause = Session.Asked } -> Exited code
        | Session.Ended { code = 0; cause = Session.By_itself } -> Exited 0
        | Session.Ended { code; cause = Session.By_itself } -> Failed code);
      address = Option.fold ~none:(Option.map (Printf.sprintf "http://localhost:%d/") t.order.port) ~some:Option.some heard;
    }

  let tail t count =
    Mutex.protect t.lock (fun () ->
        let skipped = Queue.length t.lines - max 0 count in
        List.filteri (fun i _ -> i >= skipped) (List.of_seq (Queue.to_seq t.lines)))

  let start ?(lines = 2000) ~root ~id device order =
    Result.map
      (fun session ->
        let t = { order; session; lock = Mutex.create (); pending = Buffer.create 256; heard = None; lines = Queue.create () } in
        let heard () =
          let line = Line.of_raw (Buffer.contents t.pending) in
          Buffer.clear t.pending;
          Queue.push (Line.to_string line) t.lines;
          if Queue.length t.lines > lines then ignore (Queue.pop t.lines);
          t.heard <- (match t.heard with Some _ as heard -> heard | None -> Line.address line)
        in
        ignore
          (Session.watch session (function
            | Session.Output text ->
                Mutex.protect t.lock (fun () ->
                    String.iter (function '\n' -> heard () | c -> if Buffer.length t.pending < 4096 then Buffer.add_char t.pending c) text)
            | Session.Exit _ -> Mutex.protect t.lock (fun () -> if Buffer.length t.pending > 0 then heard ())));
        t)
      (Session.start ~id ~title:order.name ~cwd:root
         ~env:(terminal_env @ Option.fold ~none:[] ~some:(fun port -> [ ("PORT", string_of_int port) ]) order.port)
         device Size.default (Session.Command order.command))

  let stop t =
    ignore (Session.finish t.session ~signal:Sys.sigterm ~grace:3.);
    Session.stop t.session ~signal:Sys.sigkill;
    (view t).state
end

let terminal () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = Sys.getcwd () in
  let seconds arguments = max 1 (min 3600 (Tool.number arguments "timeout" ~default:60)) in
  let timeout_field = Tool.optional "timeout" `Integer "How many seconds to wait, 60 by default" in
  let failure = function
    | `Tool (failure : Tool.failure) -> failure
    | `Terminal Empty_command -> { Tool.code = "empty_command"; id = `Null; text = "Empty command" }
    | `Terminal (Unknown_task name) -> { Tool.code = "unknown_task"; id = `String name; text = "No task " ^ name }
    | `Terminal Empty_name -> { Tool.code = "empty_name"; id = `Null; text = "Empty process name" }
    | `Terminal (Invalid_port port) -> { Tool.code = "invalid_port"; id = port; text = "Invalid port" }
    | `Terminal (Unknown_process name) -> { Tool.code = "unknown_process"; id = `String name; text = "No process " ^ name }
    | `Terminal (Already_running name) -> { Tool.code = "already_running"; id = `String name; text = "Already running: " ^ name }
    | `Terminal (Not_running name) -> { Tool.code = "not_running"; id = `String name; text = "Not running: " ^ name }
    | `Terminal (Unknown_session id) -> { Tool.code = "unknown_session"; id = `String id; text = "No session " ^ id }
    | `Terminal (Session_ended id) -> { Tool.code = "session_ended"; id = `String id; text = "Session ended: " ^ id }
    | `Terminal (Unknown_directory path) -> { Tool.code = "unknown_directory"; id = `String path; text = "No directory " ^ path }
    | `Terminal (Stream_unavailable error) -> { Tool.code = "stream_unavailable"; id = `Null; text = Unix.error_message error }
    | `Session (Session.Unstartable error) -> { Tool.code = "unstartable"; id = `Null; text = Unix.error_message error }
    | `Session Session.Not_running -> { Tool.code = "session_ended"; id = `Null; text = "Session ended" }
    | `Session Session.Not_a_terminal -> { Tool.code = "not_a_terminal"; id = `Null; text = "No terminal to type into" }
    | `Size given -> { Tool.code = "invalid_size"; id = given; text = "Invalid terminal size" }
  in
  let lock = Mutex.create () in
  let sessions = ref [] and processes = ref [] and count = ref 0 in
  let fresh () =
    Mutex.protect lock (fun () ->
        incr count;
        Printf.sprintf "t%d" !count)
  in
  let find id = Mutex.protect lock (fun () -> List.assoc_opt id !sessions) in
  let stream = Stream.start ~find in
  let session arguments =
    Result.bind (Tool.argument arguments "id") (fun id -> Option.to_result ~none:(`Terminal (Unknown_session id)) (find id))
  in
  let known name = Option.to_result ~none:(`Terminal (Unknown_process name)) (Mutex.protect lock (fun () -> List.assoc_opt name !processes)) in
  let running name =
    Option.bind
      (Mutex.protect lock (fun () -> List.assoc_opt name !processes))
      (fun process -> match (Process.view process).state with Running | Stopping -> Some process | Exited _ | Failed _ -> None)
  in
  let named (state : Process.state) = match state with Running | Stopping -> "running" | Exited _ -> "exited" | Failed _ -> "failed" in
  let stamp time =
    let at = Unix.gmtime time in
    `String (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec)
  in
  let launched (order : Process.order) =
    let id = fresh () in
    Result.map
      (fun process ->
        Mutex.protect lock (fun () ->
            let replaced = Option.map (fun old -> Session.id (Process.session old)) (List.assoc_opt order.name !processes) in
            processes :=
              if List.mem_assoc order.name !processes then List.map (fun (name, old) -> (name, if name = order.name then process else old)) !processes
              else !processes @ [ (order.name, process) ];
            sessions := List.filter (fun (other, _) -> Some other <> replaced) !sessions @ [ (id, Process.session process) ]);
        let view = Process.view process in
        `Assoc [ ("name", `String order.name); ("pid", `Int view.session.pid); ("state", `String (named view.state)); ("session", `String id) ])
      (Process.start ~root ~id Session.Terminal order)
  in
  let summary process =
    let view = Process.view process in
    let ended, address =
      match view.state with
      | Running | Stopping -> ([], Option.fold ~none:[] ~some:(fun url -> [ ("url", `String url) ]) view.address)
      | Exited code | Failed code -> ([ ("exitCode", `Int code) ], [])
    in
    `Assoc
      ([ ("name", `String view.order.name); ("command", `String view.order.command); ("state", `String (named view.state)); ("pid", `Int view.session.pid) ]
      @ ended
      @ [ ("startedAt", stamp view.session.started); ("session", `String view.session.id) ]
      @ Option.fold ~none:[] ~some:(fun port -> [ ("port", `Int port) ]) view.order.port
      @ address)
  in
  let owner session =
    Mutex.protect lock (fun () -> List.find_map (fun (name, process) -> if Process.session process == session then Some name else None) !processes)
  in
  let described session =
    let view = Session.view session in
    `Assoc
      ([
         ("id", `String view.id);
         ("title", `String view.title);
         ("command", match view.program with Session.Shell -> `Null | Session.Command command -> `String command);
         ("cwd", `String (match String.starts_with ~prefix:(root ^ "/") view.cwd with true -> String.sub view.cwd (String.length root + 1) (String.length view.cwd - String.length root - 1) | false -> if view.cwd = root then "." else view.cwd));
         ("pid", `Int view.pid);
         ("cols", `Int view.size.cols);
         ("rows", `Int view.size.rows);
         ("state", `String (match view.state with Session.Running -> "running" | Session.Ending -> "ending" | Session.Ended _ -> "exited"));
         ("startedAt", stamp view.started);
       ]
      @ (match view.state with Session.Ended { code; _ } -> [ ("exitCode", `Int code) ] | Session.Running | Session.Ending -> [])
      @ Option.fold ~none:[] ~some:(fun name -> [ ("process", `String name) ]) (owner session))
  in
  let opened cwd size program =
    let id = fresh () in
    Result.map
      (fun session ->
        Mutex.protect lock (fun () -> sessions := !sessions @ [ (id, session) ]);
        session)
      (Session.start ~id ~cwd ~env:terminal_env Session.Terminal size program)
  in
  let forgotten session = Mutex.protect lock (fun () -> sessions := List.filter (fun (_, other) -> other != session) !sessions) in
  let name_field = Tool.required "name" `String "The process name, for example \"npm: dev\"" in
  let id_field = Tool.required "id" `String "The session id from pty_open or pty_list, such as \"t1\"" in
  let size_fields need =
    [
      { Tool.key = "cols"; kind = `Integer; about = "Columns, 120 by default"; need };
      { Tool.key = "rows"; kind = `Integer; about = "Rows, 30 by default"; need };
    ]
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
    {
      name = "start_process";
      about =
        "Start a long-running process (/bin/sh -c) on its own terminal in the project root, such as a dev server or a watcher. It runs \
         until stopped and is killed when this server exits; its output is kept for process_logs, and its terminal session for the pty \
         tools.";
      access = Tool.Changes;
      fields =
        [
          name_field;
          Tool.required "command" `String "The command, for example \"npm run dev\"";
          Tool.optional "port" `Integer "The port it serves on: passed as PORT and used as its address until it prints one";
        ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Process.order arguments) (fun order ->
                 match running order.name with Some _ -> Error (`Terminal (Already_running order.name)) | None -> launched order)));
    };
    {
      name = "list_processes";
      about = "Long-running processes: their state, pid, exit code, start time, port, the local URL they serve and their terminal session.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("processes", `List (List.map (fun (_, process) -> summary process) (Mutex.protect lock (fun () -> !processes)))) ]));
    };
    {
      name = "process_logs";
      about = "The last lines a process printed (terminal colours removed, up to 2000).";
      access = Tool.Reads;
      fields = [ name_field; Tool.optional "tail" `Integer "How many last lines, all by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun process ->
                 `Assoc
                   [
                     ( "lines",
                       `List (List.map (fun line -> `String line) (Process.tail process (Tool.number arguments "tail" ~default:2000))) );
                   ])
               (Result.bind (Tool.argument arguments "name") known)));
    };
    {
      name = "stop_process";
      about = "Stop a running process and everything it started: SIGTERM to its process group, then SIGKILL after 3 seconds.";
      access = Tool.Changes;
      fields = [ name_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "name") (fun name ->
                 Result.bind (known name) (fun _ ->
                     Option.fold ~none:(Error (`Terminal (Not_running name)))
                       ~some:(fun process ->
                         ignore (Process.stop process);
                         Ok (summary process))
                       (running name)))));
    };
    {
      name = "restart_process";
      about = "Stop a process if it runs, then start its command again under the same name, on a new terminal session.";
      access = Tool.Changes;
      fields = [ name_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "name") (fun name ->
                 Result.bind (known name) (fun process ->
                     match Option.map Process.stop (running name) with
                     | Some (Running | Stopping) -> Error (`Terminal (Already_running name))
                     | Some (Exited _ | Failed _) | None -> launched (Process.view process).order))));
    };
    {
      name = "pty_open";
      about =
        "Open a terminal session: the person's login shell (or a command through /bin/sh -c) on a pseudo-terminal, in the project root \
         or cwd. It lives until pty_close or until this server exits; the IDE's terminals attach to it by id.";
      access = Tool.Changes;
      fields =
        size_fields `Optional
        @ [
            Tool.optional "cwd" `String "The working directory, relative to the project root";
            Tool.optional "command" `String "A command to run instead of the login shell";
          ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Size.of_arguments arguments) (fun size ->
                 let wanted = Option.value ~default:"." (Tool.text arguments "cwd") in
                 let cwd = if Filename.is_relative wanted then Filename.concat root wanted else wanted in
                 match Sys.is_directory cwd with
                 | true ->
                     Result.map described
                       (opened cwd size
                          (Option.fold ~none:Session.Shell
                             ~some:(fun command -> if String.trim command = "" then Session.Shell else Session.Command command)
                             (Tool.text arguments "command")))
                 | false | (exception Sys_error _) -> Error (`Terminal (Unknown_directory wanted)))));
    };
    {
      name = "pty_list";
      about = "Terminal sessions: id, title, command, folder (relative to the project), pid, size, state, exit code and the process each belongs to.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("sessions", `List (List.map (fun (_, session) -> described session) (Mutex.protect lock (fun () -> !sessions)))) ]));
    };
    {
      name = "pty_write";
      about = "Type into a session: the bytes as a person's keys would send them, so Enter is \"\\r\" and Ctrl+C is \"\\u0003\".";
      access = Tool.Changes;
      fields = [ id_field; Tool.required "data" `String "What to type" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (session arguments) (fun session ->
                 Result.bind (Tool.argument arguments "data") (fun data ->
                     Result.map
                       (fun () -> `Assoc [ ("id", `String (Session.id session)); ("bytes", `Int (String.length data)) ])
                       (Result.map_error
                          (function
                            | `Session Session.Not_running -> `Terminal (Session_ended (Session.id session))
                            | `Session (Session.Unstartable _ | Session.Not_a_terminal) as other -> other)
                          (Session.write session data))))));
    };
    {
      name = "pty_screen";
      about = "What a session's screen shows now: its rows as text, the cursor (1-based), which screen is drawn, and the last lines of history.";
      access = Tool.Reads;
      fields = [ id_field; Tool.optional "scrollback" `Integer "How many lines of history above the screen, none by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun session ->
                 let screen = Session.screen session ~scrollback:(max 0 (Tool.number arguments "scrollback" ~default:0)) in
                 let strings lines = `List (List.map (fun line -> `String line) lines) in
                 `Assoc
                   [
                     ("id", `String (Session.id session));
                     ("cols", `Int screen.size.cols);
                     ("rows", `Int screen.size.rows);
                     ("cursor", `Assoc [ ("row", `Int screen.cursor.row); ("column", `Int screen.cursor.column) ]);
                     ("buffer", `String (match screen.buffer with Screen.Main -> "main" | Screen.Alternate -> "alternate"));
                     ("lines", strings screen.lines);
                     ("scrollback", strings screen.scrollback);
                   ])
               (session arguments)));
    };
    {
      name = "pty_resize";
      about = "Resize a session's terminal; its program gets SIGWINCH.";
      access = Tool.Changes;
      fields = id_field :: size_fields `Required;
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (session arguments) (fun session ->
                 Result.map
                   (fun size ->
                     Session.resize session size;
                     described session)
                   (Size.of_arguments arguments))));
    };
    {
      name = "pty_close";
      about = "End a session and everything it started: SIGHUP to its shell, then SIGKILL after 2 seconds.";
      access = Tool.Changes;
      fields = [ id_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun session ->
                 ignore (Session.finish session ~signal:Sys.sighup ~grace:2.);
                 let final = described session in
                 (match owner session with Some _ -> () | None -> forgotten session);
                 final)
               (session arguments)));
    };
    {
      name = "pty_run";
      about =
        "Run a command (/bin/sh -c) on a fresh terminal in the project root, wait for it, and return what the terminal showed, as a person \
         would read it.";
      access = Tool.Changes;
      fields = (Tool.required "command" `String "The command" :: timeout_field :: size_fields `Optional);
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "command") (fun command ->
                 Result.bind (if String.trim command = "" then Error (`Terminal Empty_command) else Size.of_arguments arguments) (fun size ->
                     let started = Unix.gettimeofday () and limit = seconds arguments in
                     Result.map
                       (fun session ->
                         let timed_out =
                           match Session.settle session ~until:(started +. float_of_int limit) with
                           | Session.Ended _ -> `Null
                           | Session.Running | Session.Ending ->
                               ignore (Session.finish session ~signal:Sys.sigkill ~grace:2.);
                               `Assoc [ ("seconds", `Int limit) ]
                         in
                         forgotten session;
                         `Assoc
                           [
                             ( "exitCode",
                               `Int
                                 (match ((Session.view session).state, timed_out) with
                                 | Session.Ended { code; _ }, `Null -> code
                                 | _ -> 124) );
                             ("transcript", `String (String.concat "\n" (Session.transcript session)));
                             ("durationMs", `Int (int_of_float ((Unix.gettimeofday () -. started) *. 1000.)));
                             ("timedOut", timed_out);
                           ])
                       (opened root size (Session.Command command))))));
    };
    {
      name = "pty_stream";
      about = "Where to stream sessions live: a local port and its key (see the IDE's /pty endpoint, which relays browsers to it).";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun (stream : Stream.t) -> `Assoc [ ("port", `Int stream.port); ("key", `String stream.key) ])
               (Result.map_error (fun (`Stream error) -> `Terminal (Stream_unavailable error)) stream)));
    };
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("terminal", terminal) ]

let answers =
  let ran =
    Answer.(
      Fields
        [
          required "exitCode" Whole;
          required "output" Text;
          required "durationMs" Whole;
          required "timedOut" (Maybe (Fields [ required "seconds" Whole ]));
          required "truncated" (Maybe (Fields [ required "shownBytes" Whole; required "totalBytes" Whole ]));
        ])
  in
  Answer.
    [
      ("run_command", ran);
      ("run_task", ran);
      ("list_tasks", Fields [ required "tasks" (Many (Fields [ required "name" Text; required "command" Text; required "source" Text ])) ]);
      ( "list_processes",
        Fields
          [
            required "processes"
              (Many
                 (Fields
                    [
                      required "name" Text;
                      required "command" Text;
                      required "state" (Choice [ "running"; "exited"; "failed" ]);
                      required "pid" Whole;
                      optional "exitCode" Whole;
                      required "startedAt" Text;
                      required "session" Text;
                      optional "port" Whole;
                      optional "url" Text;
                    ]));
          ] );
      ("process_logs", Fields [ required "lines" (Many Text) ]);
    ]
