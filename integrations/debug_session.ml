open Jsonkit.Primitives

(** A breakpoint a person asked for: its line, and the condition or log message it carries. *)
type breakpoint = { line : int; condition : string option; message : string option }

(** Why the debuggee paused: the adapter's reason, the paused thread, and its description. *)
type pause = { reason : string; thread : int; text : string option }

(** Where the debuggee behind one connection stands. *)
type phase =
  | Handshaking  (** Before the adapter's [initialized] event. *)
  | Configurable  (** [initialized] came: breakpoints and [configurationDone] are due. *)
  | Running
  | Paused of pause
  | Finished

(** Whether an adapter could place a breakpoint. *)
type verdict = Bound | Unbound

(** What an adapter said about one requested breakpoint. *)
type mark = { id : int option; verdict : verdict; placed : int option; reason : string option }

(** One connection to the adapter: the first, or one more js-debug asked for with [startDebugging]. *)
type target = {
  wire : Debug_wire.t;
  mutable phase : phase;
  mutable exit : int option;
  marks : (string, mark list) Hashtbl.t;  (** By absolute path, in the order the breakpoints were sent. *)
}

(** A line the debuggee or the adapter printed, with its DAP category. *)
type line = { category : string; text : string }

(** A frame of the paused thread; [path] is absolute when the source is a file. *)
type frame = { id : int; name : string; path : string option; source : string; line : int; column : int }

(** How the session reaches its adapter: the adapter's own stdio, or the port it listens on. *)
type endpoint = Piped | Port of int

(** Whether the session still debugs something. *)
type life = Live | Over

(** What a session is doing, as one consistent reading; [stop] counts the pauses so far. *)
type state = Starting | Running | Stopped of { target : target; pause : pause; stop : int } | Ended of { exit : int option }

(** Why a session did not start or answer. *)
type error =
  | Unstartable of { program : string; report : string }  (** The adapter did not start; the system's report. *)
  | Unannounced of { tail : string option }  (** The adapter printed no port to connect to. *)
  | Unreachable of { port : int; report : string }
  | Lost of { tail : string option }  (** The adapter went away during the handshake; its last stderr line. *)
  | Not_stopped
  | Not_running
  | No_threads

(** What a session was started with: its id and name, the adapter and the request with its DAP arguments. *)
type order = { id : int; name : string; ready : Debug_adapter.ready; plan : Debug_adapter.plan; configuration : Yojson.Basic.t }

(** A debug session: its adapter process, its connections and what the debuggee printed. *)
type t = {
  order : order;
  process : Debug_process.t;
  endpoint : endpoint;
  wanted : unit -> (string * breakpoint list) list;
  lock : Mutex.t;
  mutable targets : target list;
  mutable life : life;
  mutable stops : int;
  mutable frames : (int * frame list) option;  (** The frames of the stop numbered [stops], once read. *)
  lines : line Queue.t;
  partial : (string, Buffer.t) Hashtbl.t;
}

(** A file a request names. *)
type source = { path : string; name : string } [@@deriving to_json]

(** A breakpoint as setBreakpoints sends it. *)
type wanted = {
  line : int;
  condition : string option; [@option] [@drop_default]
  log_message : string option; [@key "logMessage"] [@option] [@drop_default]
}
[@@deriving to_json]

type setting = { source : source; breakpoints : wanted list; source_modified : bool [@key "sourceModified"] } [@@deriving to_json]

(** What an adapter says of one breakpoint, in setBreakpoints' answer or a breakpoint event. *)
type answered = { id : int option; [@option] verified : bool option; [@option] line : int option; [@option] message : string option [@option] }
[@@deriving of_json]

type placed = { breakpoints : Derived.Foreign.t list [@default []] } [@@deriving of_json]

(** What the client tells an adapter about itself. *)
type client = {
  client_id : string; [@key "clientID"]
  client_name : string; [@key "clientName"]
  adapter_id : string; [@key "adapterID"]
  locale : string;
  lines_start_at1 : bool; [@key "linesStartAt1"]
  columns_start_at1 : bool; [@key "columnsStartAt1"]
  path_format : string; [@key "pathFormat"]
  supports_variable_type : bool; [@key "supportsVariableType"]
  supports_run_in_terminal_request : bool; [@key "supportsRunInTerminalRequest"]
  supports_start_debugging_request : bool; [@key "supportsStartDebuggingRequest"]
  supports_progress_reporting : bool; [@key "supportsProgressReporting"]
}
[@@deriving to_json]

type disconnect = { restart : bool; terminate_debuggee : bool [@key "terminateDebuggee"] } [@@deriving to_json]

(** Why the debuggee stopped, as the stopped event says. *)
type stopped = { reason : string option; [@option] thread_id : int option; [@key "threadId"] [@option] description : string option [@option] }
[@@deriving of_json]

type exited = { exit_code : int option [@key "exitCode"] [@option] } [@@deriving of_json]
type output = { category : string option; [@option] output : string option [@option] } [@@deriving of_json]
type changed = { breakpoint : answered option [@option] } [@@deriving of_json]
type process = { system_process_id : int option [@key "systemProcessId"] [@option] } [@@deriving of_json]

(** What js-debug's startDebugging asks for: another connection, with its request and configuration. *)
type child = { request : string option; [@option] configuration : Derived.Foreign.t option [@option] } [@@deriving of_json]

(** A thread of the debuggee. *)
type thread = { id : int option [@option] } [@@deriving of_json]

type threads = { threads : thread Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]
type threaded = { thread_id : int [@key "threadId"] } [@@deriving to_json]
type tracing = { thread_id : int; [@key "threadId"] start_frame : int; [@key "startFrame"] levels : int } [@@deriving to_json]

(** Where a frame's code comes from, and whether to show it. *)
type origin = { path : string option; [@option] name : string option; [@option] presentation_hint : string option [@key "presentationHint"] [@option] }
[@@deriving of_json]

(** A frame as stackTrace answers it. *)
type traced = {
  id : int option; [@option]
  name : string option; [@option]
  source : origin option; [@option]
  line : int option; [@option]
  column : int option; [@option]
  presentation_hint : string option; [@key "presentationHint"] [@option]
}
[@@deriving of_json]

type trace = { stack_frames : traced Derived.Sifted.t [@key "stackFrames"] [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

let phase t target = Mutex.protect t.lock (fun () -> target.phase)

let state t =
  Mutex.protect t.lock (fun () ->
      match (List.find_map (fun target -> match target.phase with Paused pause -> Some (target, pause) | _ -> None) t.targets, t.life, t.targets) with
      | Some (target, pause), Live, _ -> Stopped { target; pause; stop = t.stops }
      | _, Over, _ -> Ended { exit = List.find_map (fun target -> target.exit) (List.rev t.targets) }
      | None, Live, { phase = Handshaking | Configurable; _ } :: _ -> Starting
      | None, Live, _ -> Running)

let output t count =
  Mutex.protect t.lock (fun () ->
      let pending =
        Hashtbl.fold
          (fun category buffer pending ->
            if Buffer.length buffer = 0 then pending
            else { category; text = Terminal.Line.to_string (Terminal.Line.of_raw (Buffer.contents buffer)) } :: pending)
          t.partial []
      in
      let all = List.of_seq (Queue.to_seq t.lines) @ pending in
      let skipped = List.length all - max 0 count in
      List.filteri (fun index _ -> index >= skipped) all)

let place t target path breakpoints =
  Result.map
    (fun reply ->
      let { breakpoints = answers } = Result.value ~default:{ breakpoints = [] } (Derived.Foreign.read placed_of_json reply) in
      let marks =
        List.map
          (fun answer ->
            let ({ id; verified; line; message } : answered) =
              Result.value ~default:{ id = None; verified = None; line = None; message = None } (Derived.Foreign.read answered_of_json answer)
            in
            { id; verdict = (match verified with Some true -> Bound | Some false | None -> Unbound); placed = line; reason = message })
          answers
      in
      Mutex.protect t.lock (fun () -> Hashtbl.replace target.marks path marks))
    (Debug_wire.request target.wire "setBreakpoints"
       (setting_to_json
          {
            source = { path; name = Filename.basename path };
            breakpoints =
              List.map (fun ({ line; condition; message } : breakpoint) -> { line; condition; log_message = message }) breakpoints;
            source_modified = false;
          })
       ~seconds:5.)

let handshake t target ~request ~configuration =
  let ( let* ) = Result.bind in
  let* _ =
    Debug_wire.request target.wire "initialize"
      (client_to_json
         {
           client_id = "teaide";
           client_name = "TeaIDE";
           adapter_id = Debug_adapter.identifier t.order.ready;
           locale = "en";
           lines_start_at1 = true;
           columns_start_at1 = true;
           path_format = "path";
           supports_variable_type = true;
           supports_run_in_terminal_request = false;
           supports_start_debugging_request = true;
           supports_progress_reporting = false;
         })
      ~seconds:10.
  in
  let pending = Debug_wire.send target.wire request configuration in
  let deadline = Unix.gettimeofday () +. 20. in
  let configured () =
    List.iter (fun (path, breakpoints) -> ignore (place t target path breakpoints)) (t.wanted ());
    let* _ = Debug_wire.request target.wire "configurationDone" (Derived.Empty.to_json Derived.Empty.Empty) ~seconds:10. in
    Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Configurable | Handshaking -> Running | other -> other));
    Ok ()
  in
  let rec settle answer =
    let answer = match answer with Some _ -> answer | None -> Debug_wire.poll target.wire pending in
    match (answer, phase t target) with
    | Some (Error error), _ -> Error error
    | Some (Ok _), Configurable -> configured ()
    | None, Configurable ->
        let* () = configured () in
        Result.map ignore (Debug_wire.await target.wire pending ~seconds:20.)
    | Some (Ok _), (Running | Paused _ | Finished) -> Ok ()
    | None, (Running | Paused _ | Finished) -> Result.map ignore (Debug_wire.await target.wire pending ~seconds:20.)
    | _, Handshaking when Unix.gettimeofday () > deadline -> Error (`Wire (Debug_wire.Silent { command = "initialized"; seconds = 20. }))
    | _, Handshaking ->
        Thread.delay 0.01;
        settle answer
  in
  settle None

let rec heard t target incoming =
  let body reader empty = match incoming with Debug_wire.Event { body; _ } -> Result.value ~default:empty (Derived.Foreign.read reader body) | Reverse _ | Hangup -> empty in
  let printed category text =
    Mutex.protect t.lock (fun () ->
        let buffer =
          Option.value
            ~default:
              (let fresh = Buffer.create 128 in
               Hashtbl.replace t.partial category fresh;
               fresh)
            (Hashtbl.find_opt t.partial category)
        in
        let push raw =
          Queue.push { category; text = Terminal.Line.to_string (Terminal.Line.of_raw raw) } t.lines;
          if Queue.length t.lines > 2000 then ignore (Queue.pop t.lines)
        in
        String.iter
          (function
            | '\n' ->
                push (Buffer.contents buffer);
                Buffer.clear buffer
            | c -> if Buffer.length buffer < 8192 then Buffer.add_char buffer c)
          text)
  in
  let finished () =
    match
      Mutex.protect t.lock (fun () ->
          target.phase <- Finished;
          match t.targets with
          | first :: _ when first == target ->
              t.life <- Over;
              `Root
          | _ -> `Child)
    with
    | `Root ->
        ignore
          (Thread.create
             (fun () ->
               ignore (Debug_wire.request target.wire "disconnect" (disconnect_to_json { restart = false; terminate_debuggee = true }) ~seconds:2.);
               Debug_process.stop t.process)
             ())
    | `Child -> ()
  in
  match incoming with
  | Event { event = "initialized"; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Handshaking -> Configurable | other -> other))
  | Event { event = "stopped"; _ } ->
      let ({ reason; thread_id; description } : stopped) = body stopped_of_json { reason = None; thread_id = None; description = None } in
      Mutex.protect t.lock (fun () ->
          t.stops <- t.stops + 1;
          target.phase <- Paused { reason = Option.value ~default:"" reason; thread = Option.value ~default:0 thread_id; text = description })
  | Event { event = "continued"; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Paused _ -> Running | other -> other))
  | Event { event = "exited"; _ } ->
      let { exit_code } = body exited_of_json { exit_code = None } in
      Mutex.protect t.lock (fun () -> target.exit <- exit_code)
  | Event { event = "terminated"; _ } -> finished ()
  | Event { event = "output"; _ } -> (
      let { category; output } = body output_of_json { category = None; output = None } in
      let output = Option.value ~default:"" output in
      match Option.value ~default:"" category with "telemetry" -> () | "" -> printed "console" output | category -> printed category output)
  | Event { event = "breakpoint"; _ } ->
      let { breakpoint } = body changed_of_json { breakpoint = None } in
      Option.iter
        (fun ((answer : answered), id) ->
          Mutex.protect t.lock (fun () ->
              Hashtbl.filter_map_inplace
                (fun _ marks ->
                  Some
                    (List.map
                       (fun (mark : mark) ->
                         if mark.id = Some id then
                           {
                             mark with
                             verdict = (match answer.verified with Some true -> Bound | Some false | None -> Unbound);
                             placed = Option.fold ~none:mark.placed ~some:Option.some answer.line;
                           }
                         else mark)
                       marks))
                target.marks))
        (Option.bind breakpoint (fun (answer : answered) -> Option.map (fun id -> (answer, id)) answer.id))
  | Event { event = "process"; _ } ->
      let { system_process_id } = body process_of_json { system_process_id = None } in
      Option.iter (Debug_process.note t.process) system_process_id
  | Event _ -> ()
  | Reverse { seq; command = "startDebugging"; arguments } ->
      Debug_wire.respond target.wire ~seq ~command:"startDebugging" (Ok (Derived.Empty.to_json Derived.Empty.Empty));
      let { request; configuration } = Result.value ~default:{ request = None; configuration = None } (Derived.Foreign.read child_of_json arguments) in
      ignore
        (Thread.create
           (fun () ->
             ignore
               (joined t ~request:(Option.value ~default:"" request)
                  (Derived.Foreign.to_json (Option.value ~default:(Derived.Foreign.Foreign `Null) configuration))))
           ())
  | Reverse { seq; command; _ } -> Debug_wire.respond target.wire ~seq ~command (Error ("TeaIDE does not support " ^ command))
  | Hangup -> finished ()

and joined t ~request configuration =
  match t.endpoint with
  | Piped -> Error (`Session Not_running)
  | Port port -> (
      match
        let socket = Unix.socket ~cloexec:true Unix.PF_INET Unix.SOCK_STREAM 0 in
        try
          Unix.connect socket (Unix.ADDR_INET (Unix.inet_addr_loopback, port));
          socket
        with error ->
          Unix.close socket;
          raise error
      with
      | exception Unix.Unix_error (error, _, _) -> Error (`Session (Unreachable { port; report = Unix.error_message error }))
      | socket ->
          let target = { wire = Debug_wire.make ~input:socket ~output:socket; phase = Handshaking; exit = None; marks = Hashtbl.create 8 } in
          Mutex.protect t.lock (fun () -> t.targets <- t.targets @ [ target ]);
          Debug_wire.listen target.wire (heard t target);
          Result.map (fun () -> target) (handshake t target ~request ~configuration))

let start ~root ~wanted order =
  let invocation, transport = Debug_adapter.invocation order.ready in
  match Debug_process.spawn ~cwd:root invocation with
  | Error (`Process (program, error)) -> Error (`Session (Unstartable { program; report = Unix.error_message error }))
  | Ok process -> (
      let session endpoint =
        {
          order;
          process;
          endpoint;
          wanted;
          lock = Mutex.create ();
          targets = [];
          life = Live;
          stops = 0;
          frames = None;
          lines = Queue.create ();
          partial = Hashtbl.create 4;
        }
      in
      let request = match order.plan with Debug_adapter.Launch _ -> "launch" | Attach _ -> "attach" in
      let configuration = order.configuration in
      let opened =
        match transport with
        | Debug_adapter.Stdio ->
            let t = session Piped in
            let target = { wire = Debug_wire.make ~input:process.stdout ~output:process.stdin; phase = Handshaking; exit = None; marks = Hashtbl.create 8 } in
            t.targets <- [ target ];
            Debug_wire.listen target.wire (heard t target);
            Result.map (fun () -> t) (handshake t target ~request ~configuration)
        | Debug_adapter.Listening -> (
            (try Unix.close process.stdin with Unix.Unix_error _ -> ());
            match Debug_process.announced process ~seconds:10. with
            | None -> Error (`Session (Unannounced { tail = Debug_process.tail process }))
            | Some port ->
                let t = session (Port port) in
                Result.map (fun _ -> t) (joined t ~request configuration))
      in
      Result.map_error
        (fun error ->
          Debug_process.stop process;
          match error with `Wire Debug_wire.Closed -> `Session (Lost { tail = Debug_process.tail process }) | other -> other)
        opened)

let stop t =
  (match Mutex.protect t.lock (fun () -> (t.life, List.rev t.targets)) with
  | Live, targets ->
      let deadline = Unix.gettimeofday () +. 3. in
      List.iter
        (fun (target, pending) -> ignore (Debug_wire.await target.wire pending ~seconds:(Float.max 0. (deadline -. Unix.gettimeofday ()))))
        (List.filter_map
           (fun target ->
             match phase t target with
             | Finished -> None
             | Handshaking | Configurable | Running | Paused _ ->
                 Some
                   ( target,
                     Debug_wire.send target.wire "disconnect"
                       (disconnect_to_json
                          { restart = false; terminate_debuggee = (match t.order.plan with Debug_adapter.Launch _ -> true | Attach _ -> false) }) ))
           targets)
  | Over, _ -> ());
  Mutex.protect t.lock (fun () ->
      t.life <- Over;
      List.iter (fun target -> target.phase <- Finished) t.targets);
  Debug_process.stop t.process

let settle t ~seconds =
  let deadline = Unix.gettimeofday () +. seconds in
  let rec wait () =
    match state t with
    | Stopped _ | Ended _ -> ()
    | (Starting | Running) when Unix.gettimeofday () >= deadline -> ()
    | Starting | Running ->
        Thread.delay 0.02;
        wait ()
  in
  wait ()

let frames t =
  match state t with
  | Stopped { target; pause; _ } -> (
      match Mutex.protect t.lock (fun () -> (t.stops, t.frames)) with
      | stops, Some (cached, frames) when cached = stops -> Ok (target, frames)
      | stops, _ ->
          Result.map
            (fun reply ->
              let { stack_frames = Sifted all } = Result.value ~default:{ stack_frames = Sifted [] } (Derived.Foreign.read trace_of_json reply) in
              let hint given = Option.value ~default:"" given in
              let frames =
                List.map
                  (fun ({ id; name; source; line; column; _ } : traced) ->
                    let path = hint (Option.bind source (fun (source : origin) -> source.path)) in
                    {
                      id = Option.value ~default:0 id;
                      name = Option.value ~default:"" name;
                      path = (if Filename.is_relative path then None else Some path);
                      source = (match hint (Option.bind source (fun (source : origin) -> source.name)) with "" -> path | named -> named);
                      line = Option.value ~default:0 line;
                      column = Option.value ~default:0 column;
                    })
                  (match
                     List.filter
                       (fun (frame : traced) ->
                         hint frame.presentation_hint <> "label"
                         && hint (Option.bind frame.source (fun (source : origin) -> source.presentation_hint)) <> "deemphasize")
                       all
                   with
                  | [] -> all
                  | shown -> shown)
              in
              Mutex.protect t.lock (fun () -> t.frames <- Some (stops, frames));
              (target, frames))
            (Debug_wire.request target.wire "stackTrace" (tracing_to_json { thread_id = pause.thread; start_frame = 0; levels = 50 }) ~seconds:5.))
  | Starting | Running | Ended _ -> Error (`Session Not_stopped)

let resume t command =
  match state t with
  | Stopped { target; pause; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- Running);
      Result.map_error
        (fun error ->
          Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Running -> Paused pause | other -> other));
          error)
        (Result.map ignore (Debug_wire.request target.wire command (threaded_to_json { thread_id = pause.thread }) ~seconds:10.))
  | Starting | Running | Ended _ -> Error (`Session Not_stopped)

let pause t =
  match (state t, Mutex.protect t.lock (fun () -> List.find_opt (fun target -> target.phase = Running) (List.rev t.targets))) with
  | Running, Some target ->
      Result.bind (Debug_wire.request target.wire "threads" (Derived.Empty.to_json Derived.Empty.Empty) ~seconds:5.) (fun reply ->
          Option.fold ~none:(Error (`Session No_threads))
            ~some:(fun thread -> Result.map ignore (Debug_wire.request target.wire "pause" (threaded_to_json { thread_id = thread }) ~seconds:5.))
            (let { threads = Sifted threads } = Result.value ~default:{ threads = Sifted [] } (Derived.Foreign.read threads_of_json reply) in
             List.find_map (fun ({ id } : thread) -> id) threads))
  | (Starting | Running | Stopped _ | Ended _), _ -> Error (`Session Not_running)

let ask t ~stopped command arguments =
  match (state t, stopped) with
  | Stopped { target; _ }, (`Needed | `Optional) -> Debug_wire.request target.wire command arguments ~seconds:5.
  | (Starting | Running), `Optional ->
      Option.fold ~none:(Error (`Session Not_running))
        ~some:(fun target -> Debug_wire.request target.wire command arguments ~seconds:5.)
        (Mutex.protect t.lock (fun () -> List.find_opt (fun target -> target.phase = Running) (List.rev t.targets)))
  | (Starting | Running | Ended _), `Needed -> Error (`Session Not_stopped)
  | Ended _, `Optional -> Error (`Session Not_running)

let replace t path breakpoints =
  List.iter
    (fun target -> match phase t target with Running | Paused _ -> ignore (place t target path breakpoints) | Handshaking | Configurable | Finished -> ())
    (Mutex.protect t.lock (fun () -> t.targets))

let marks t path =
  Mutex.protect t.lock (fun () ->
      List.filter_map (fun target -> match target.phase with Finished -> None | _ -> Hashtbl.find_opt target.marks path) t.targets)
