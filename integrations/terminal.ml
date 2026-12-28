open Jsonkit.Primitives

(** A task the project declares: how the person calls it, the shell command, and the file it came from. *)
type task = { label : string; command : string; source : string }

(** Why a terminal call failed. *)
type error =
  | Empty_command
  | Unknown_task of string
  | Empty_name
  | Invalid_port of int
  | Unknown_process of string
  | Already_running of string
  | Not_running of string
  | Unknown_session of string
  | Session_ended of string
  | Unknown_directory of string
  | Stream_unavailable of Unix.error

(** How long a command was let run before it was stopped. *)
type waited = { seconds : int } [@@deriving to_json, jsonschema]

(** Output cut to its first bytes. *)
type truncated = { shown_bytes : int; [@key "shownBytes"] total_bytes : int [@key "totalBytes"] } [@@deriving to_json, jsonschema]

(** What a command did. *)
type ran = {
  exit_code : int; [@key "exitCode"]
  output : string;
  took : Duration.t; [@key "durationMs"]
  timed_out : waited option; [@key "timedOut"]
  truncated : truncated option;
}
[@@deriving to_json, jsonschema]

(** A command to run, and how long to wait for it. *)
type command = {
  command : string; [@description "The command"]
  timeout : Derived.Number.t option; [@option] [@description "How many seconds to wait, 600 by default"]
  cwd : string option; [@option] [@description "Where it runs, relative to the project root or absolute; the project root by default"]
}
[@@deriving of_json, jsonschema]

(** A process to start. *)
type start = {
  name : string; [@description "The process name, for example \"npm: dev\""]
  command : string; [@description "The command, for example \"npm run dev\""]
  port : int option; [@option] [@description "The port it serves on: passed as PORT and used as its address until it prints one"]
  cwd : string option; [@option] [@description "Where it runs, relative to the project root or absolute; the project root by default"]
}
[@@deriving of_json, jsonschema]

let execute root ~folder ~seconds command =
  let limit = 200 * 1024 in
  let started = Unix.gettimeofday () in
  let reading, writing = Unix.pipe ~cloexec:true () and over, ending = Unix.pipe ~cloexec:true () in
  match Unix.fork () with
  | 0 -> (
      try
        ignore (Unix.setsid ());
        Unix.chdir folder;
        Unix.dup2 (Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0) Unix.stdin;
        Unix.dup2 writing Unix.stdout;
        Unix.dup2 writing Unix.stderr;
        let program, arguments = Toolchain.wrapped ~root "/bin/sh" [ "-c"; command ] in
        Unix.execvp program (Array.of_list (program :: arguments))
      with _ -> Unix._exit 127)
  | child ->
      Unix.close writing;
      let status = Atomic.make None in
      let reaper =
        Thread.create
          (fun () ->
            let rec reap () = match Unix.waitpid [] child with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
            Atomic.set status (Some (reap ()));
            Unix.close ending)
          ()
      in
      let output = Buffer.create 4096 and chunk = Bytes.create 65536 in
      let deadline = started +. float_of_int seconds and cancelling = Option.to_list (Cancelling.heard ()) in
      let read () =
        match Unix.read reading chunk 0 (Bytes.length chunk) with
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> `Nothing
        | 0 -> `Closed
        | n ->
            Buffer.add_subbytes output chunk 0 (max 0 (min n (limit + 1 - Buffer.length output)));
            `Bytes n
      in
      let rec leftover ~until total =
        match Unix.select [ reading ] [] [] 0. with
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> leftover ~until total
        | [], _, _ -> total
        | _ when Unix.gettimeofday () > until -> total
        | _ -> ( match read () with `Closed -> total | `Nothing -> leftover ~until total | `Bytes n -> leftover ~until (total + n))
      in
      let rec drain watched total =
        let left = deadline -. Unix.gettimeofday () in
        if left <= 0. then (`Timed_out, total)
        else
          match Unix.select (watched @ (over :: cancelling)) [] [] left with
          | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain watched total
          | [], _, _ -> (`Timed_out, total)
          | ready, _, _ when List.exists (fun heard -> List.mem heard ready) cancelling -> (`Cancelled, total)
          | ready, _, _ when List.mem over ready ->
              (`Finished, if List.is_empty watched then total else leftover ~until:(Unix.gettimeofday () +. Duration.to_seconds (Duration.of_seconds 0.5)) total)
          | _ -> ( match read () with `Closed -> drain [] total | `Nothing -> drain watched total | `Bytes n -> drain watched (total + n))
      in
      let ending, total = drain [ reading ] 0 in
      Unix.close reading;
      (match ending with
      | `Timed_out | `Cancelled -> List.iter (fun process -> try Unix.kill process Sys.sigkill with Unix.Unix_error _ -> ()) [ -child; child ]
      | `Finished -> ());
      Thread.join reaper;
      Unix.close over;
      let ended = Option.fold ~none:0 ~some:(fun status -> Exit_status.code (Exit_status.of_unix status)) (Atomic.get status) in
      let code, timed_out = match ending with `Timed_out -> (124, Some { seconds }) | `Finished | `Cancelled -> (ended, None) in
      let shown = Utf8.first (Utf8.Size.bytes limit) (Buffer.contents output) in
      {
        exit_code = code;
        output = Utf8.of_raw shown;
        took = Duration.between started (Unix.gettimeofday ());
        timed_out;
        truncated = (if total > limit then Some { shown_bytes = String.length shown; total_bytes = total } else None);
      }

(** What a package.json says of its scripts. *)
type package = { scripts : Derived.Keys.t option [@option] } [@@deriving of_json]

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
        Result.fold ~error:(fun _ -> [])
          ~ok:(fun { scripts } ->
            Option.fold ~none:[]
              ~some:(fun (Derived.Keys.Keys scripts) ->
                List.map (fun script -> { label = "npm: " ^ script; command = "npm run " ^ shell script; source = "package.json" }) scripts)
              scripts)
          (Derived.parsed package_of_json text))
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

(** Where a line is drawn next: at its end, or from its start again, over what it holds. *)
type drawn = Forward | Returned

(** A line a process printed, without terminal control sequences, in valid UTF-8. *)
module Line : sig
  type t

  val of_raw : string -> t
  val to_string : t -> string
end = struct
  type t = string

  let of_raw raw =
    let n = String.length raw in
    let plain = Buffer.create n in
    let rec control i = if i >= n then n else match raw.[i] with '\x40' .. '\x7e' -> i + 1 | _ -> control (i + 1) in
    let rec command i =
      if i >= n then n
      else match raw.[i] with '\x07' -> i + 1 | '\x1b' when i + 1 < n && raw.[i + 1] = '\\' -> i + 2 | _ -> command (i + 1)
    in
    let rec walk drawn i =
      if i < n then
        match (raw.[i], drawn) with
        | '\r', _ -> walk Returned (i + 1)
        | _, Returned ->
            Buffer.clear plain;
            walk Forward i
        | '\x1b', Forward when i + 1 < n && raw.[i + 1] = '[' -> walk Forward (control (i + 2))
        | '\x1b', Forward when i + 1 < n && raw.[i + 1] = ']' -> walk Forward (command (i + 2))
        | '\x1b', Forward -> walk Forward (i + 2)
        | '\t', Forward ->
            Buffer.add_char plain '\t';
            walk Forward (i + 1)
        | ('\x00' .. '\x1f' | '\x7f'), Forward -> walk Forward (i + 1)
        | c, Forward ->
            Buffer.add_char plain c;
            walk Forward (i + 1)
    in
    walk Forward 0;
    Utf8.of_raw (Buffer.contents plain)

  let to_string t = t
end

(** A line as it is printed: what it was drawn over with replaces it, and only its first bytes are kept. *)
module Unfinished : sig
  type t

  val create : unit -> t
  val add : t -> char -> unit
  val view : t -> Line.t option
  val clear : t -> unit
end = struct
  type t = { text : Buffer.t; mutable drawn : drawn }

  let limit = 4096
  let create () = { text = Buffer.create 256; drawn = Forward }

  let clear t =
    Buffer.clear t.text;
    t.drawn <- Forward

  let add t c =
    match (c, t.drawn) with
    | '\r', _ -> t.drawn <- Returned
    | _, drawn ->
        (match drawn with Returned -> clear t | Forward -> ());
        if Buffer.length t.text <= limit then Buffer.add_char t.text c

  let view t = if Buffer.length t.text = 0 then None else Some (Line.of_raw (Utf8.first (Utf8.Size.bytes limit) (Buffer.contents t.text)))
end

(** A long-running process the server owns: a named session, on a terminal or a pipe, with the last lines it printed. *)
module Process : sig
  (** What to run: the name a person knows it by, the shell command, and the port it serves on when given. *)
  type order = private { name : string; command : string; port : int option; cwd : string option  (** Where it runs, when not the project root. *) }

  (** How a process stands: running, asked to stop, or ended with its exit code by itself or on request. *)
  type state = Running | Stopping | Exited of int | Failed of int

  type t

  (** One consistent reading of a process; [address] is the local URL it announced, or its port's. *)
  type view = { order : order; session : Session.view; state : state; address : string option }

  val order : start -> (order, [> `Terminal of error ]) result
  val ordered : name:string -> command:string -> (order, [> `Terminal of error ]) result
  val start : ?lines:int -> root:string -> id:string -> Session.device -> order -> (t, [> `Session of Session.error ]) result
  val stop : t -> state
  val view : t -> view
  val tail : t -> int -> string list
  val session : t -> Session.t
end = struct
  type order = { name : string; command : string; port : int option; cwd : string option }
  type state = Running | Stopping | Exited of int | Failed of int
  type view = { order : order; session : Session.view; state : state; address : string option }

  type t = {
    order : order;
    session : Session.t;
    lock : Mutex.t;
    pending : Unfinished.t;
    mutable heard : string option;  (** The first local URL the process printed. *)
    lines : string Queue.t;
  }

  let ordered ~name ~command =
    match (String.trim name, String.trim command) with
    | "", _ -> Error (`Terminal Empty_name)
    | _, "" -> Error (`Terminal Empty_command)
    | _, _ -> Ok { name; command; port = None; cwd = None }

  let order ({ name; command; port; cwd } : start) =
    Result.bind (ordered ~name ~command) (fun order ->
        let order = { order with cwd = Option.bind cwd (fun cwd -> if String.trim cwd <> "" then Some cwd else None) } in
        Option.fold ~none:(Ok order)
          ~some:(fun port -> if port > 0 && port < 65536 then Ok { order with port = Some port } else Error (`Terminal (Invalid_port port)))
          port)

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
        let t = { order; session; lock = Mutex.create (); pending = Unfinished.create (); heard = None; lines = Queue.create () } in
        let heard line =
          Unfinished.clear t.pending;
          Queue.push line t.lines;
          if Queue.length t.lines > lines then ignore (Queue.pop t.lines);
          t.heard <- (match t.heard with Some _ as heard -> heard | None -> Served.address line)
        in
        ignore
          (Session.watch session (function
            | Session.Output text ->
                Mutex.protect t.lock (fun () ->
                    String.iter (function '\n' -> heard (Option.fold ~none:"" ~some:Line.to_string (Unfinished.view t.pending)) | c -> Unfinished.add t.pending c) text)
            | Session.Exit _ -> Mutex.protect t.lock (fun () -> Option.iter (fun line -> heard (Line.to_string line)) (Unfinished.view t.pending))));
        t)
      (Session.start ~id ~title:order.name
         ~cwd:(Option.fold ~none:root ~some:(fun cwd -> if Filename.is_relative cwd then Filename.concat root cwd else cwd) order.cwd)
         ~env:(terminal_env @ Option.fold ~none:[] ~some:(fun port -> [ ("PORT", string_of_int port) ]) order.port)
         device Size.default (Session.Command (Toolchain.shell ~root order.command)))

  let stop t =
    ignore (Session.finish t.session ~signal:Sys.sigterm ~grace:3.);
    Session.stop t.session ~signal:Sys.sigkill;
    (view t).state
end

(** A process's state as a client reads it. *)
type process_state = Running [@name "running"] | Exited [@name "exited"] | Failed [@name "failed"] [@@deriving to_json, jsonschema] [@@compact_variants]

(** A process just started. *)
type launched = { name : string; pid : int; state : process_state; session : string } [@@deriving to_json]

(** A process as list_processes tells it. *)
type summary = {
  name : string;
  command : string;
  state : process_state;
  pid : int;
  exit_code : int option; [@key "exitCode"] [@option] [@drop_default]
  started_at : string; [@key "startedAt"]
  session : string;
  port : int option; [@option] [@drop_default]
  cwd : string option; [@option] [@drop_default]
  url : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

(** A terminal session's state. *)
type session_state = Live [@name "running"] | Ending [@name "ending"] | Ended [@name "exited"] [@@deriving to_json, jsonschema] [@@compact_variants]

(** A terminal session as a client reads it. *)
type described = {
  id : string;
  title : string;
  command : string option; [@option]
  cwd : string;
  pid : int;
  cols : int;
  rows : int;
  state : session_state;
  started_at : string; [@key "startedAt"]
  exit_code : int option; [@key "exitCode"] [@option] [@drop_default]
  process : string option; [@option] [@drop_default]
  programs : int; [@description "How many programs run in it beside its shell or its command"]
}
[@@deriving to_json, jsonschema]

(** A project task as list_tasks tells it. *)
type listed_task = { name : string; command : string; source : string } [@@deriving to_json, jsonschema]

(** The project's tasks. *)
type tasks = { tasks : listed_task list } [@@deriving to_json, jsonschema]

(** A task to run. *)
type run_task = {
  name : string; [@description "The task name, for example \"dune: build\""]
  timeout : Derived.Number.t option; [@option] [@description "How many seconds to wait, 600 by default"]
  cwd : string option; [@option] [@description "Where it runs, relative to the project root or absolute; the project root by default"]
}
[@@deriving of_json, jsonschema]

(** The long-running processes. *)
type processes = { processes : summary list } [@@deriving to_json, jsonschema]

(** A process by name, and how many of its last lines. *)
type logs = {
  name : string; [@description "The process name, for example \"npm: dev\""]
  tail : Derived.Number.t option; [@option] [@description "How many last lines, all by default"]
}
[@@deriving of_json, jsonschema]

(** Lines a process printed. *)
type lines = { lines : string list } [@@deriving to_json, jsonschema]

(** A process by name. *)
type process = { name : string [@description "The process name, for example \"npm: dev\""] } [@@deriving of_json, jsonschema]

(** A session to open. *)
type opening = {
  cols : int option; [@option] [@description "Columns, 120 by default"]
  rows : int option; [@option] [@description "Rows, 30 by default"]
  cwd : string option; [@option] [@description "The working directory, relative to the project root"]
  command : string option; [@option] [@description "A command to run instead of the login shell"]
}
[@@deriving of_json, jsonschema]

(** The sessions open. *)
type sessions = { sessions : described list } [@@deriving to_json, jsonschema]

(** Keys to type into a session. *)
type typing = {
  id : string; [@description "The session id from pty_open or pty_list, such as \"t1-2f9c\""]
  data : string; [@description "What to type"]
}
[@@deriving of_json, jsonschema]

(** How much was typed. *)
type typed = { id : string; bytes : int } [@@deriving to_json]

(** A session's screen to read. *)
type looking = {
  id : string; [@description "The session id from pty_open or pty_list, such as \"t1-2f9c\""]
  scrollback : Derived.Number.t option; [@option] [@description "How many lines of history above the screen, none by default"]
}
[@@deriving of_json, jsonschema]

(** Where the cursor stands, from 1. *)
type cursor = { row : int; column : int } [@@deriving to_json]

(** Which screen a session draws. *)
type buffer = Main [@name "main"] | Alternate [@name "alternate"] [@@deriving to_json] [@@compact_variants]

(** What a session's screen shows. *)
type screen = { id : string; cols : int; rows : int; cursor : cursor; buffer : buffer; lines : string list; scrollback : string list } [@@deriving to_json]

(** A session's new size. *)
type resizing = {
  id : string; [@description "The session id from pty_open or pty_list, such as \"t1-2f9c\""]
  cols : int; [@description "Columns, 120 by default"]
  rows : int; [@description "Rows, 30 by default"]
}
[@@deriving of_json, jsonschema]

(** A session by id. *)
type session = { id : string [@description "The session id from pty_open or pty_list, such as \"t1-2f9c\""] } [@@deriving of_json, jsonschema]

(** A command to run on a fresh terminal. *)
type terminal_run = {
  command : string; [@description "The command"]
  timeout : Derived.Number.t option; [@option] [@description "How many seconds to wait, 600 by default"]
  cols : int option; [@option] [@description "Columns, 120 by default"]
  rows : int option; [@option] [@description "Rows, 30 by default"]
  cwd : string option; [@option] [@description "Where it runs, relative to the project root or absolute; the project root by default"]
}
[@@deriving of_json, jsonschema]

(** What a terminal showed for a command. *)
type transcript = {
  exit_code : int; [@key "exitCode"]
  transcript : string;
  took : Duration.t; [@key "durationMs"]
  timed_out : waited option; [@key "timedOut"]
}
[@@deriving to_json]

(** Where sessions stream. *)
type streamed = { port : int; key : string } [@@deriving to_json, jsonschema]

let terminal () =
  Sys.set_signal Sys.sigpipe (Sys.Signal_handle ignore);
  let root = Sys.getcwd () in
  let seconds timeout = max 1 (min 3600 (Derived.Number.value ~default:600 timeout)) in
  let failure = function
    | `Terminal Empty_command -> { Tool.code = "empty_command"; id = Tool.Nothing; text = "Empty command" }
    | `Terminal (Unknown_task name) -> { Tool.code = "unknown_task"; id = Tool.Named name; text = "No task " ^ name }
    | `Terminal Empty_name -> { Tool.code = "empty_name"; id = Tool.Nothing; text = "Empty process name" }
    | `Terminal (Invalid_port port) -> { Tool.code = "invalid_port"; id = Tool.Numbered port; text = "Invalid port" }
    | `Terminal (Unknown_process name) -> { Tool.code = "unknown_process"; id = Tool.Named name; text = "No process " ^ name }
    | `Terminal (Already_running name) -> { Tool.code = "already_running"; id = Tool.Named name; text = "Already running: " ^ name }
    | `Terminal (Not_running name) -> { Tool.code = "not_running"; id = Tool.Named name; text = "Not running: " ^ name }
    | `Terminal (Unknown_session id) -> { Tool.code = "unknown_session"; id = Tool.Named id; text = "No session " ^ id }
    | `Terminal (Session_ended id) -> { Tool.code = "session_ended"; id = Tool.Named id; text = "Session ended: " ^ id }
    | `Terminal (Unknown_directory path) -> { Tool.code = "unknown_directory"; id = Tool.Named path; text = "No directory " ^ path }
    | `Terminal (Stream_unavailable error) -> { Tool.code = "stream_unavailable"; id = Tool.Nothing; text = Unix.error_message error }
    | `Session (Session.Unstartable error) -> { Tool.code = "unstartable"; id = Tool.Nothing; text = Unix.error_message error }
    | `Session Session.Not_running -> { Tool.code = "session_ended"; id = Tool.Nothing; text = "Session ended" }
    | `Session Session.Not_a_terminal -> { Tool.code = "not_a_terminal"; id = Tool.Nothing; text = "No terminal to type into" }
    | `Size given -> { Tool.code = "invalid_size"; id = Tool.Described (Size.asked_to_json given); text = "Invalid terminal size" }
  in
  let lock = Mutex.create () in
  let sessions = ref [] and processes = ref [] and count = ref 0 in
  let fresh =
    let server = Random.State.bits (Random.State.make_self_init ()) in
    fun () ->
      Mutex.protect lock (fun () ->
          incr count;
          Printf.sprintf "t%d-%x" !count server)
  in
  let find id = Mutex.protect lock (fun () -> List.assoc_opt id !sessions) in
  let stream = Stream.start ~find in
  let session id = Option.to_result ~none:(`Terminal (Unknown_session id)) (find id) in
  let known name = Option.to_result ~none:(`Terminal (Unknown_process name)) (Mutex.protect lock (fun () -> List.assoc_opt name !processes)) in
  let running name =
    Option.bind
      (Mutex.protect lock (fun () -> List.assoc_opt name !processes))
      (fun process -> match (Process.view process).state with Running | Stopping -> Some process | Exited _ | Failed _ -> None)
  in
  let named (state : Process.state) = match state with Running | Stopping -> Running | Exited _ -> Exited | Failed _ -> Failed in
  let stamp time =
    let at = Unix.gmtime time in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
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
        ({ name = order.name; pid = view.session.pid; state = named view.state; session = id } : launched))
      (Process.start ~root ~id Session.Terminal order)
  in
  let summary process =
    let view = Process.view process in
    let exit_code, url = match view.state with Running | Stopping -> (None, view.address) | Exited code | Failed code -> (Some code, None) in
    {
      name = view.order.name;
      command = view.order.command;
      state = named view.state;
      pid = view.session.pid;
      exit_code;
      started_at = stamp view.session.started;
      session = view.session.id;
      port = view.order.port;
      cwd = view.order.cwd;
      url;
    }
  in
  let owner session =
    Mutex.protect lock (fun () -> List.find_map (fun (name, process) -> if Process.session process == session then Some name else None) !processes)
  in
  let described session =
    let view = Session.view session in
    {
      id = view.id;
      title = view.title;
      command = (match view.program with Session.Shell -> None | Session.Command command -> Some command);
      cwd = (match String.starts_with ~prefix:(root ^ "/") view.cwd with true -> String.sub view.cwd (String.length root + 1) (String.length view.cwd - String.length root - 1) | false -> if view.cwd = root then "." else view.cwd);
      pid = view.pid;
      cols = view.size.cols;
      rows = view.size.rows;
      state = (match view.state with Session.Running -> Live | Session.Ending -> Ending | Session.Ended _ -> Ended);
      started_at = stamp view.started;
      exit_code = (match view.state with Session.Ended { code; _ } -> Some code | Session.Running | Session.Ending -> None);
      process = owner session;
      programs = view.programs;
    }
  in
  let opened cwd size program =
    let id = fresh () in
    Result.map
      (fun session ->
        Mutex.protect lock (fun () -> sessions := !sessions @ [ (id, session) ]);
        session)
      (Session.start ~id ~cwd ~env:terminal_env Session.Terminal size
         (match program with Session.Shell -> Session.Shell | Command command -> Command (Toolchain.shell ~root command)))
  in
  let forgotten session = Mutex.protect lock (fun () -> sessions := List.filter (fun (_, other) -> other != session) !sessions) in
  let folder_of cwd =
    let wanted = Option.value ~default:"." cwd in
    let folder = if Filename.is_relative wanted then Filename.concat root wanted else wanted in
    match Sys.is_directory folder with true -> Ok folder | false | (exception Sys_error _) -> Error (`Terminal (Unknown_directory wanted))
  in
  [
    Tool.typed ~answer:ran_jsonschema ~name:"run_command" ~about:"Run a shell command (/bin/sh -c) in the project root or cwd." Changes
      { schema = command_jsonschema; of_json = command_of_json } ran_to_json (fun ({ command; timeout; cwd } : command) ->
        Result.map_error failure
          (if String.trim command = "" then Error (`Terminal Empty_command)
           else Result.map (fun folder -> execute root ~folder ~seconds:(seconds timeout) command) (folder_of cwd)));
    Tool.typed ~answer:tasks_jsonschema ~name:"list_tasks" ~about:"Project tasks: dune build/test, npm scripts from package.json, make targets from the Makefile."
      Reads Derived.nothing tasks_to_json (fun () ->
        Ok { tasks = List.map (fun (task : task) -> ({ name = task.label; command = task.command; source = task.source } : listed_task)) (tasks root) });
    Tool.typed ~answer:ran_jsonschema ~name:"run_task" ~about:"Run a project task by its name from list_tasks." Changes
      { schema = run_task_jsonschema; of_json = run_task_of_json } ran_to_json (fun ({ name; timeout; cwd } : run_task) ->
        Result.map_error failure
          (Result.bind (folder_of cwd) (fun folder ->
               Result.map
                 (fun (task : task) -> execute root ~folder ~seconds:(seconds timeout) task.command)
                 (Option.to_result ~none:(`Terminal (Unknown_task name)) (List.find_opt (fun (task : task) -> task.label = name) (tasks folder))))));
    Tool.typed ~name:"start_process"
      ~about:
        "Start a long-running process (/bin/sh -c) on its own terminal in the project root, such as a dev server or a watcher. It runs \
         until stopped and is killed when this server exits; its output is kept for process_logs, and its terminal session for the pty \
         tools."
      Changes { schema = start_jsonschema; of_json = start_of_json } launched_to_json (fun asked ->
        Result.map_error failure
          (Result.bind (Process.order asked) (fun (order : Process.order) ->
               match running order.name with Some _ -> Error (`Terminal (Already_running order.name)) | None -> launched order)));
    Tool.typed ~answer:processes_jsonschema ~name:"list_processes"
      ~about:"Long-running processes: their state, pid, exit code, start time, port, the local URL they serve and their terminal session."
      Reads Derived.nothing processes_to_json (fun () ->
        Ok { processes = List.map (fun (_, process) -> summary process) (Mutex.protect lock (fun () -> !processes)) });
    Tool.typed ~answer:lines_jsonschema ~name:"process_logs" ~about:"The last lines a process printed (terminal colours removed, up to 2000)." Reads
      { schema = logs_jsonschema; of_json = logs_of_json } lines_to_json (fun ({ name; tail } : logs) ->
        Result.map_error failure (Result.map (fun process -> ({ lines = Process.tail process (Derived.Number.value ~default:2000 tail) } : lines)) (known name)));
    Tool.typed ~name:"stop_process" ~about:"Stop a running process and everything it started: SIGTERM to its process group, then SIGKILL after 3 seconds."
      Changes { schema = process_jsonschema; of_json = process_of_json } summary_to_json (fun ({ name } : process) ->
        Result.map_error failure
          (Result.bind (known name) (fun _ ->
               Option.fold ~none:(Error (`Terminal (Not_running name)))
                 ~some:(fun process ->
                   ignore (Process.stop process);
                   Ok (summary process))
                 (running name))));
    Tool.typed ~name:"restart_process" ~about:"Stop a process if it runs, then start its command again under the same name, on a new terminal session."
      Changes { schema = process_jsonschema; of_json = process_of_json } launched_to_json (fun ({ name } : process) ->
        Result.map_error failure
          (Result.bind (known name) (fun process ->
               match Option.map Process.stop (running name) with
               | Some (Running | Stopping) -> Error (`Terminal (Already_running name))
               | Some (Exited _ | Failed _) | None -> launched (Process.view process).order)));
    Tool.typed ~name:"pty_open"
      ~about:
        "Open a terminal session: the person's login shell (or a command through /bin/sh -c) on a pseudo-terminal, in the project root \
         or cwd. It lives until pty_close or until this server exits; the IDE's terminals attach to it by id."
      Changes { schema = opening_jsonschema; of_json = opening_of_json } described_to_json (fun ({ cols; rows; cwd; command } : opening) ->
        Result.map_error failure
          (Result.bind (Size.of_asked { cols; rows }) (fun size ->
               Result.bind (folder_of cwd) (fun folder ->
                   Result.map described
                     (opened folder size
                        (Option.fold ~none:Session.Shell
                           ~some:(fun command -> if String.trim command = "" then Session.Shell else Session.Command command)
                           command))))));
    Tool.typed ~name:"pty_list" ~answer:sessions_jsonschema
      ~about:"Terminal sessions: id, title, command, folder (relative to the project), pid, size, state, exit code and the process each belongs to."
      Reads Derived.nothing sessions_to_json (fun () ->
        Ok { sessions = List.map (fun (_, session) -> described session) (Mutex.protect lock (fun () -> !sessions)) });
    Tool.typed ~name:"pty_write" ~about:"Type into a session: the bytes as a person's keys would send them, so Enter is \"\\r\" and Ctrl+C is \"\\u0003\"."
      Changes { schema = typing_jsonschema; of_json = typing_of_json } typed_to_json (fun ({ id; data } : typing) ->
        Result.map_error failure
          (Result.bind (session id) (fun session ->
               Result.map
                 (fun () -> ({ id = Session.id session; bytes = String.length data } : typed))
                 (Result.map_error
                    (function
                      | `Session Session.Not_running -> `Terminal (Session_ended (Session.id session))
                      | `Session (Session.Unstartable _ | Session.Not_a_terminal) as other -> other)
                    (Session.write session data)))));
    Tool.typed ~name:"pty_screen"
      ~about:"What a session's screen shows now: its rows as text, the cursor (1-based), which screen is drawn, and the last lines of history."
      Reads { schema = looking_jsonschema; of_json = looking_of_json } screen_to_json (fun ({ id; scrollback } : looking) ->
        Result.map_error failure
          (Result.map
             (fun session ->
               let screen = Session.screen session ~scrollback:(max 0 (Derived.Number.value ~default:0 scrollback)) in
               ({
                  id = Session.id session;
                  cols = screen.size.cols;
                  rows = screen.size.rows;
                  cursor = { row = screen.cursor.row; column = screen.cursor.column };
                  buffer = (match screen.buffer with Screen.Main -> Main | Screen.Alternate -> Alternate);
                  lines = screen.lines;
                  scrollback = screen.scrollback;
                }
                 : screen))
             (session id)));
    Tool.typed ~name:"pty_resize" ~about:"Resize a session's terminal; its program gets SIGWINCH." Changes
      { schema = resizing_jsonschema; of_json = resizing_of_json } described_to_json (fun ({ id; cols; rows } : resizing) ->
        Result.map_error failure
          (Result.bind (session id) (fun session ->
               Result.map
                 (fun size ->
                   Session.resize session size;
                   described session)
                 (Size.of_asked { cols = Some cols; rows = Some rows }))));
    Tool.typed ~name:"pty_close" ~about:"End a session and everything it started: SIGHUP to its shell, then SIGKILL after 2 seconds." Changes
      { schema = session_jsonschema; of_json = session_of_json } described_to_json (fun ({ id } : session) ->
        Result.map_error failure
          (Result.map
             (fun session ->
               ignore (Session.finish session ~signal:Sys.sighup ~grace:2.);
               let final = described session in
               Option.fold ~none:(forgotten session) ~some:ignore (owner session);
               final)
             (session id)));
    Tool.typed ~name:"pty_run"
      ~about:
        "Run a command (/bin/sh -c) on a fresh terminal in the project root or cwd, wait for it, and return what the terminal showed, as a person \
         would read it."
      Changes { schema = terminal_run_jsonschema; of_json = terminal_run_of_json } transcript_to_json
      (fun ({ command; timeout; cols; rows; cwd } : terminal_run) ->
        Result.map_error failure
          (Result.bind (if String.trim command = "" then Error (`Terminal Empty_command) else Size.of_asked { cols; rows }) (fun size ->
               let started = Unix.gettimeofday () and limit = seconds timeout in
               Result.bind (folder_of cwd) @@ fun folder ->
               Result.map
                 (fun session ->
                   let timed_out =
                     match Session.settle session ~until:(started +. float_of_int limit) with
                     | Session.Ended _ -> None
                     | Session.Running | Session.Ending ->
                         ignore (Session.finish session ~signal:Sys.sigkill ~grace:2.);
                         Some { seconds = limit }
                   in
                   forgotten session;
                   ({
                      exit_code = (match ((Session.view session).state, timed_out) with Session.Ended { code; _ }, None -> code | _ -> 124);
                      transcript = String.concat "\n" (Session.transcript session);
                      took = Duration.between started (Unix.gettimeofday ());
                      timed_out;
                    }
                     : transcript))
                 (opened folder size (Session.Command command)))));
    Tool.typed ~name:"pty_stream" ~answer:streamed_jsonschema ~about:"Where to stream sessions live: a local port and its key (see the IDE's /pty endpoint, which relays browsers to it)."
      Reads Derived.nothing streamed_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun (stream : Stream.t) -> ({ port = stream.port; key = stream.key } : streamed))
             (Result.map_error (fun (`Stream error) -> `Terminal (Stream_unavailable error)) stream)));
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("terminal", terminal) ]
