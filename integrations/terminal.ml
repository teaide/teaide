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
  | Unstartable of { name : string; error : Unix.error }

let exit_code = function
  | Unix.WEXITED code -> code
  | Unix.WSIGNALED signal | Unix.WSTOPPED signal ->
      128
      + Option.value ~default:0
          (List.assoc_opt signal
             [
               (Sys.sighup, 1); (Sys.sigint, 2); (Sys.sigquit, 3); (Sys.sigabrt, 6); (Sys.sigkill, 9); (Sys.sigsegv, 11);
               (Sys.sigpipe, 13); (Sys.sigalrm, 14); (Sys.sigterm, 15);
             ])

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
      let code, timed_out =
        match ending with `Timed_out -> (124, `Assoc [ ("seconds", `Int seconds) ]) | `Finished -> (exit_code status, `Null)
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

(** A long-running process the server owns, alone in its process group, with the last lines it printed. *)
module Process : sig
  (** What to run: the name a person knows it by, the shell command, and the port it serves on when given. *)
  type order = private { name : string; command : string; port : int option }

  (** How a process stands: running, asked to stop, or ended with its exit code by itself or on request. *)
  type state = Running | Stopping | Exited of int | Failed of int

  type t

  (** One consistent reading of a process; [address] is the local URL it announced, or its port's. *)
  type view = { order : order; pid : int; started : float; state : state; address : string option }

  val order : Yojson.Safe.t -> (order, [> `Tool of Tool.failure | `Terminal of error ]) result
  val ordered : name:string -> command:string -> (order, [> `Terminal of error ]) result
  val start : ?lines:int -> root:string -> order -> (t, [> `Terminal of error ]) result
  val stop : t -> state
  val view : t -> view
  val tail : t -> int -> string list
end = struct
  type order = { name : string; command : string; port : int option }
  type state = Running | Stopping | Exited of int | Failed of int
  type view = { order : order; pid : int; started : float; state : state; address : string option }

  type t = {
    order : order;
    pid : int;
    started : float;
    lock : Mutex.t;
    mutable life : state;
    mutable heard : string option;  (** The first local URL the process printed. *)
    lines : string Queue.t;
  }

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

  let view t =
    Mutex.protect t.lock (fun () ->
        {
          order = t.order;
          pid = t.pid;
          started = t.started;
          state = t.life;
          address = Option.fold ~none:(Option.map (Printf.sprintf "http://localhost:%d/") t.order.port) ~some:Option.some t.heard;
        })

  let tail t count =
    Mutex.protect t.lock (fun () ->
        let skipped = Queue.length t.lines - max 0 count in
        List.filteri (fun i _ -> i >= skipped) (List.of_seq (Queue.to_seq t.lines)))

  let start ?(lines = 2000) ~root order =
    match
      let reading, writing = Unix.pipe ~cloexec:true () in
      let watched, lifeline = Unix.pipe ~cloexec:true () in
      match Unix.fork () with
      | exception error ->
          List.iter Unix.close [ reading; writing; watched; lifeline ];
          raise error
      | 0 -> (
          try
            ignore (Unix.setsid ());
            (match Unix.fork () with
            | 0 ->
                let null = Unix.openfile "/dev/null" [ Unix.O_WRONLY; Unix.O_CLOEXEC ] 0 in
                Unix.dup2 ~cloexec:false watched Unix.stdin;
                Unix.dup2 ~cloexec:false null Unix.stdout;
                Unix.dup2 ~cloexec:false null Unix.stderr;
                Unix.execv "/bin/sh" [| "/bin/sh"; "-c"; "trap '' HUP INT TERM; read gone; kill -TERM 0; sleep 3; kill -KILL 0" |]
            | _ -> ());
            Unix.chdir root;
            Option.iter (fun port -> Unix.putenv "PORT" (string_of_int port)) order.port;
            Unix.dup2 ~cloexec:false (Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0) Unix.stdin;
            Unix.dup2 ~cloexec:false writing Unix.stdout;
            Unix.dup2 ~cloexec:false writing Unix.stderr;
            Unix.execv "/bin/sh" [| "/bin/sh"; "-c"; order.command |]
          with _ -> Unix._exit 127)
      | pid ->
          Unix.close writing;
          Unix.close watched;
          (pid, reading, lifeline)
    with
    | exception Unix.Unix_error (error, _, _) -> Error (`Terminal (Unstartable { name = order.name; error }))
    | pid, reading, lifeline ->
        let t =
          { order; pid; started = Unix.gettimeofday (); lock = Mutex.create (); life = Running; heard = None; lines = Queue.create () }
        in
        let read () =
          let chunk = Bytes.create 65536 and pending = Buffer.create 256 in
          let heard () =
            let line = Line.of_raw (Buffer.contents pending) in
            Buffer.clear pending;
            Mutex.protect t.lock (fun () ->
                Queue.push (Line.to_string line) t.lines;
                if Queue.length t.lines > lines then ignore (Queue.pop t.lines);
                t.heard <- Option.fold ~none:(Line.address line) ~some:Option.some t.heard)
          in
          let rec drain () =
            match Unix.read reading chunk 0 (Bytes.length chunk) with
            | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain ()
            | exception Unix.Unix_error _ -> ()
            | 0 -> ()
            | n ->
                Bytes.iter
                  (function '\n' -> heard () | c -> if Buffer.length pending < 4096 then Buffer.add_char pending c)
                  (Bytes.sub chunk 0 n);
                drain ()
          in
          drain ();
          if Buffer.length pending > 0 then heard ();
          Unix.close reading
        in
        let wait () =
          let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
          let code = exit_code (reap ()) in
          Unix.close lifeline;
          Mutex.protect t.lock (fun () -> t.life <- (match (t.life, code) with Stopping, _ | _, 0 -> Exited code | _ -> Failed code))
        in
        ignore (Thread.create read ());
        ignore (Thread.create wait ());
        Ok t

  let stop t =
    let signal number = try Unix.kill (-t.pid) number with Unix.Unix_error _ -> () in
    let rec settled deadline =
      match Mutex.protect t.lock (fun () -> t.life) with
      | (Exited _ | Failed _) as ended -> ended
      | (Running | Stopping) as going when Unix.gettimeofday () > deadline -> going
      | Running | Stopping ->
          Thread.delay 0.05;
          settled deadline
    in
    Mutex.protect t.lock (fun () -> t.life <- (match t.life with Running -> Stopping | other -> other));
    signal Sys.sigterm;
    let state =
      match settled (Unix.gettimeofday () +. 3.) with
      | (Exited _ | Failed _) as ended -> ended
      | Running | Stopping ->
          signal Sys.sigkill;
          settled (Unix.gettimeofday () +. 2.)
    in
    signal Sys.sigkill;
    state
end

let terminal () =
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
    | `Terminal (Unstartable { name; error }) -> { Tool.code = "unstartable"; id = `String name; text = Unix.error_message error }
  in
  let processes = ref [] in
  let known name = Option.to_result ~none:(`Terminal (Unknown_process name)) (List.assoc_opt name !processes) in
  let running name =
    Option.bind (List.assoc_opt name !processes) (fun process ->
        match (Process.view process).state with Running | Stopping -> Some process | Exited _ | Failed _ -> None)
  in
  let named (state : Process.state) =
    match state with Running | Stopping -> "running" | Exited _ -> "exited" | Failed _ -> "failed"
  in
  let launched (order : Process.order) =
    Result.map
      (fun process ->
        let view = Process.view process in
        processes :=
          if List.mem_assoc order.name !processes then List.map (fun (name, old) -> (name, if name = order.name then process else old)) !processes
          else !processes @ [ (order.name, process) ];
        `Assoc [ ("name", `String order.name); ("pid", `Int view.pid); ("state", `String (named view.state)) ])
      (Process.start ~root order)
  in
  let summary process =
    let view = Process.view process in
    let at = Unix.gmtime view.started in
    let ended, address =
      match view.state with
      | Running | Stopping -> ([], Option.fold ~none:[] ~some:(fun url -> [ ("url", `String url) ]) view.address)
      | Exited code | Failed code -> ([ ("exitCode", `Int code) ], [])
    in
    `Assoc
      ([ ("name", `String view.order.name); ("command", `String view.order.command); ("state", `String (named view.state)); ("pid", `Int view.pid) ]
      @ ended
      @ [
          ( "startedAt",
            `String
              (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec) );
        ]
      @ Option.fold ~none:[] ~some:(fun port -> [ ("port", `Int port) ]) view.order.port
      @ address)
  in
  let name_field = Tool.required "name" `String "The process name, for example \"npm: dev\"" in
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
        "Start a long-running process (/bin/sh -c) in the project root, such as a dev server or a watcher. It runs until stopped and is \
         killed when this server exits; its output is kept for process_logs.";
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
      about = "Long-running processes: their state, pid, exit code, start time, port and the local URL they serve.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("processes", `List (List.map (fun (_, process) -> summary process) !processes)) ]));
    };
    {
      name = "process_logs";
      about = "The last lines a process printed (stdout and stderr, terminal colours removed, up to 2000).";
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
      about = "Stop a process if it runs, then start its command again under the same name.";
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
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("terminal", terminal) ]
