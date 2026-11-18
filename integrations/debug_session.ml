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
type order = { id : int; name : string; ready : Debug_adapter.ready; plan : Debug_adapter.plan; configuration : Yojson.Safe.t }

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
      let marks =
        List.map
          (fun answer ->
            {
              id = Lsp_json.number (Lsp_json.member "id" answer);
              verdict = (match Lsp_json.member "verified" answer with `Bool true -> Bound | _ -> Unbound);
              placed = Lsp_json.number (Lsp_json.member "line" answer);
              reason = Option.map Lsp_json.text (Lsp_json.present (Lsp_json.member "message" answer));
            })
          (Lsp_json.items (Lsp_json.member "breakpoints" reply))
      in
      Mutex.protect t.lock (fun () -> Hashtbl.replace target.marks path marks))
    (Debug_wire.request target.wire "setBreakpoints"
       (`Assoc
          [
            ("source", `Assoc [ ("path", `String path); ("name", `String (Filename.basename path)) ]);
            ( "breakpoints",
              `List
                (List.map
                   (fun (breakpoint : breakpoint) ->
                     `Assoc
                       ([ ("line", `Int breakpoint.line) ]
                       @ Option.fold ~none:[] ~some:(fun condition -> [ ("condition", `String condition) ]) breakpoint.condition
                       @ Option.fold ~none:[] ~some:(fun message -> [ ("logMessage", `String message) ]) breakpoint.message))
                   breakpoints) );
            ("sourceModified", `Bool false);
          ])
       ~seconds:5.)

let handshake t target ~request ~configuration =
  let ( let* ) = Result.bind in
  let* _ =
    Debug_wire.request target.wire "initialize"
      (`Assoc
         [
           ("clientID", `String "teaide");
           ("clientName", `String "TeaIDE");
           ("adapterID", `String (Debug_adapter.identifier t.order.ready));
           ("locale", `String "en");
           ("linesStartAt1", `Bool true);
           ("columnsStartAt1", `Bool true);
           ("pathFormat", `String "path");
           ("supportsVariableType", `Bool true);
           ("supportsRunInTerminalRequest", `Bool false);
           ("supportsStartDebuggingRequest", `Bool true);
           ("supportsProgressReporting", `Bool false);
         ])
      ~seconds:10.
  in
  let pending = Debug_wire.send target.wire request configuration in
  let deadline = Unix.gettimeofday () +. 20. in
  let configured () =
    List.iter (fun (path, breakpoints) -> ignore (place t target path breakpoints)) (t.wanted ());
    let* _ = Debug_wire.request target.wire "configurationDone" (`Assoc []) ~seconds:10. in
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
  let body = match incoming with Debug_wire.Event { body; _ } -> body | Reverse _ | Hangup -> `Null in
  let field key = Lsp_json.member key body in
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
               ignore (Debug_wire.request target.wire "disconnect" (`Assoc [ ("restart", `Bool false); ("terminateDebuggee", `Bool true) ]) ~seconds:2.);
               Debug_process.stop t.process)
             ())
    | `Child -> ()
  in
  match incoming with
  | Event { event = "initialized"; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Handshaking -> Configurable | other -> other))
  | Event { event = "stopped"; _ } ->
      Mutex.protect t.lock (fun () ->
          t.stops <- t.stops + 1;
          target.phase <-
            Paused
              {
                reason = Lsp_json.text (field "reason");
                thread = Option.value ~default:0 (Lsp_json.number (field "threadId"));
                text = Option.map Lsp_json.text (Lsp_json.present (field "description"));
              })
  | Event { event = "continued"; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Paused _ -> Running | other -> other))
  | Event { event = "exited"; _ } -> Mutex.protect t.lock (fun () -> target.exit <- Lsp_json.number (field "exitCode"))
  | Event { event = "terminated"; _ } -> finished ()
  | Event { event = "output"; _ } -> (
      match Lsp_json.text (field "category") with
      | "telemetry" -> ()
      | "" -> printed "console" (Lsp_json.text (field "output"))
      | category -> printed category (Lsp_json.text (field "output")))
  | Event { event = "breakpoint"; _ } ->
      let changed = field "breakpoint" in
      Option.iter
        (fun id ->
          Mutex.protect t.lock (fun () ->
              Hashtbl.filter_map_inplace
                (fun _ marks ->
                  Some
                    (List.map
                       (fun (mark : mark) ->
                         if mark.id = Some id then
                           {
                             mark with
                             verdict = (match Lsp_json.member "verified" changed with `Bool true -> Bound | _ -> Unbound);
                             placed = Option.fold ~none:mark.placed ~some:Option.some (Lsp_json.number (Lsp_json.member "line" changed));
                           }
                         else mark)
                       marks))
                target.marks))
        (Lsp_json.number (Lsp_json.member "id" changed))
  | Event { event = "process"; _ } -> Option.iter (Debug_process.note t.process) (Lsp_json.number (field "systemProcessId"))
  | Event _ -> ()
  | Reverse { seq; command = "startDebugging"; arguments } ->
      Debug_wire.respond target.wire ~seq ~command:"startDebugging" (Ok (`Assoc []));
      ignore (Thread.create (fun () -> ignore (joined t ~request:(Lsp_json.text (Lsp_json.member "request" arguments)) (Lsp_json.member "configuration" arguments))) ())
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
                       (`Assoc
                          [
                            ("restart", `Bool false);
                            ("terminateDebuggee", `Bool (match t.order.plan with Debug_adapter.Launch _ -> true | Attach _ -> false));
                          ]) ))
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
              let frames =
                List.map
                  (fun frame ->
                    let source = Lsp_json.member "source" frame in
                    let path = Lsp_json.text (Lsp_json.member "path" source) in
                    {
                      id = Option.value ~default:0 (Lsp_json.number (Lsp_json.member "id" frame));
                      name = Lsp_json.text (Lsp_json.member "name" frame);
                      path = (if Filename.is_relative path then None else Some path);
                      source = (match Lsp_json.text (Lsp_json.member "name" source) with "" -> path | named -> named);
                      line = Option.value ~default:0 (Lsp_json.number (Lsp_json.member "line" frame));
                      column = Option.value ~default:0 (Lsp_json.number (Lsp_json.member "column" frame));
                    })
                  (let all = Lsp_json.items (Lsp_json.member "stackFrames" reply) in
                   match
                     List.filter
                       (fun frame ->
                         Lsp_json.text (Lsp_json.member "presentationHint" frame) <> "label"
                         && Lsp_json.text (Lsp_json.member "presentationHint" (Lsp_json.member "source" frame)) <> "deemphasize")
                       all
                   with
                   | [] -> all
                   | shown -> shown)
              in
              Mutex.protect t.lock (fun () -> t.frames <- Some (stops, frames));
              (target, frames))
            (Debug_wire.request target.wire "stackTrace" (`Assoc [ ("threadId", `Int pause.thread); ("startFrame", `Int 0); ("levels", `Int 50) ]) ~seconds:5.))
  | Starting | Running | Ended _ -> Error (`Session Not_stopped)

let resume t command =
  match state t with
  | Stopped { target; pause; _ } ->
      Mutex.protect t.lock (fun () -> target.phase <- Running);
      Result.map_error
        (fun error ->
          Mutex.protect t.lock (fun () -> target.phase <- (match target.phase with Running -> Paused pause | other -> other));
          error)
        (Result.map ignore (Debug_wire.request target.wire command (`Assoc [ ("threadId", `Int pause.thread) ]) ~seconds:10.))
  | Starting | Running | Ended _ -> Error (`Session Not_stopped)

let pause t =
  match (state t, Mutex.protect t.lock (fun () -> List.find_opt (fun target -> target.phase = Running) (List.rev t.targets))) with
  | Running, Some target ->
      Result.bind (Debug_wire.request target.wire "threads" (`Assoc []) ~seconds:5.) (fun reply ->
          Option.fold ~none:(Error (`Session No_threads))
            ~some:(fun thread -> Result.map ignore (Debug_wire.request target.wire "pause" (`Assoc [ ("threadId", `Int thread) ]) ~seconds:5.))
            (List.find_map (fun thread -> Lsp_json.number (Lsp_json.member "id" thread)) (Lsp_json.items (Lsp_json.member "threads" reply))))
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
