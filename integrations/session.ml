type program = Shell | Command of string
type device = Terminal | Pipe
type cause = Asked | By_itself
type state = Running | Ending | Ended of { code : int; cause : cause }
type view = { id : string; title : string; program : program; cwd : string; pid : int; started : float; size : Size.t; state : state; programs : int }
type event = Output of string | Exit of int
type watcher = int
type error = Unstartable of Unix.error | Not_running | Not_a_terminal

(** Whether the terminal's master side is still open; only the reader closes it, once the terminal has no writer left. *)
type master = Open of Unix.file_descr | Closed

(** Whether the output has all been read: the terminal closed on the program's side. *)
type output = Flowing | Drained

(** Where the program stands: running, asked to end, reaped while its last output may still drain, or ended with watchers told. *)
type life = Live | Asked_to_end | Reaped of { code : int; cause : cause } | Told of { code : int; cause : cause }

type t = {
  id : string;
  title : string;
  program : program;
  cwd : string;
  device : device;
  pid : int;
  started : float;
  lock : Mutex.t;
  writing : Mutex.t;  (** Held while writing or resizing, so the reader never closes the master under a writer. *)
  typed : string Queue.t;  (** What was typed and the terminal has not taken yet. *)
  typing : Condition.t;  (** Something was typed, or the output has drained. *)
  mutable master : master;
  mutable life : life;
  mutable output : output;
  mutable size : Size.t;
  mutable watchers : (watcher * (event -> unit)) list;
  mutable next : watcher;
  screen : Screen.t;
  replay : Buffer.t;
}

external spawn : string -> string array -> string array -> string -> Size.t -> device -> int * Unix.file_descr
  = "teaide_pty_spawn_bytecode" "teaide_pty_spawn_native"

external resized : Unix.file_descr -> Size.t -> unit = "teaide_pty_resize"
external members : int -> int array = "teaide_session_members"
external guard : Unix.file_descr -> int = "teaide_session_guard"

(** The process-wide guard: a forked watcher told of every live session, which kills them all when this server's end of the pipe closes. *)
module Guard : sig
  val note : [ `Started | `Ended ] -> int -> unit
end = struct
  let lock = Mutex.create ()

  let pipe =
    lazy
      (let watched, lifeline = Unix.pipe ~cloexec:true () in
       ignore (guard watched);
       Unix.close watched;
       lifeline)

  let note change session =
    let message = Bytes.create 5 in
    Bytes.set message 0 (match change with `Started -> '+' | `Ended -> '-');
    Bytes.set_int32_be message 1 (Int32.of_int session);
    Mutex.protect lock (fun () -> try ignore (Unix.write (Lazy.force pipe) message 0 5) with Unix.Unix_error _ -> ())
end

let start ~id ?title ~cwd ~env device size program =
  let replay_limit = 1024 * 1024 in
  let path, argv, named =
    match program with
    | Shell ->
        let shell =
          Option.value ~default:"/bin/sh"
            (List.find_map
               (fun candidate -> Option.bind candidate (fun path -> if path <> "" && Sys.file_exists path then Some path else None))
               [ Sys.getenv_opt "SHELL"; (match Unix.getpwuid (Unix.getuid ()) with entry -> Some entry.pw_shell | exception Not_found -> None) ])
        in
        (shell, [| "-" ^ Filename.basename shell |], Filename.basename shell)
    | Command command -> ("/bin/sh", [| "sh"; "-c"; command |], command)
  in
  let environment =
    Array.of_list
      (List.filter
         (fun entry -> not (List.exists (fun (key, _) -> String.starts_with ~prefix:(key ^ "=") entry) env))
         (Array.to_list (Unix.environment ()))
      @ List.map (fun (key, value) -> key ^ "=" ^ value) env)
  in
  match spawn path argv environment cwd size device with
  | exception Unix.Unix_error (error, _, _) -> Error (`Session (Unstartable error))
  | pid, master ->
      Guard.note `Started pid;
      let t =
        {
          id;
          title = Option.value ~default:named title;
          cwd;
          program;
          device;
          pid;
          started = Unix.gettimeofday ();
          lock = Mutex.create ();
          writing = Mutex.create ();
          typed = Queue.create ();
          typing = Condition.create ();
          master = Open master;
          life = Live;
          output = Flowing;
          size;
          watchers = [];
          next = 0;
          screen = Screen.create size;
          replay = Buffer.create 4096;
        }
      in
      let read () =
        let chunk = Bytes.create 65536 in
        let rec drain () =
          match Unix.read master chunk 0 (Bytes.length chunk) with
          | exception Unix.Unix_error (Unix.EINTR, _, _) -> drain ()
          | exception Unix.Unix_error ((Unix.EAGAIN | Unix.EWOULDBLOCK), _, _) ->
              (try ignore (Unix.select [ master ] [] [] (-1.)) with Unix.Unix_error _ -> Thread.delay (Duration.to_seconds (Duration.of_seconds 0.01)));
              drain ()
          | exception Unix.Unix_error _ -> ()
          | 0 -> ()
          | n ->
              let text = Bytes.sub_string chunk 0 n in
              Mutex.protect t.lock (fun () ->
                  Screen.feed t.screen text;
                  Buffer.add_string t.replay text;
                  (if Buffer.length t.replay > replay_limit then
                     let kept = Buffer.sub t.replay (Buffer.length t.replay - (replay_limit / 2)) (replay_limit / 2) in
                     Buffer.clear t.replay;
                     Buffer.add_string t.replay
                       (Option.fold ~none:kept
                          ~some:(fun at -> String.sub kept (at + 1) (String.length kept - at - 1))
                          (String.index_opt kept '\n')));
                  List.iter (fun (_, heard) -> heard (Output text)) t.watchers);
              drain ()
        in
        drain ();
        Mutex.protect t.writing (fun () ->
            t.master <- Closed;
            Unix.close master);
        Mutex.protect t.lock (fun () ->
            t.output <- Drained;
            Condition.broadcast t.typing)
      in
      let type_ () =
        let taken () =
          Mutex.protect t.lock (fun () ->
              while Queue.is_empty t.typed && t.output = Flowing do
                Condition.wait t.typing t.lock
              done;
              match t.output with Drained -> None | Flowing -> Queue.take_opt t.typed)
        in
        let rec send text at patience =
          if at < String.length text then
            match
              Mutex.protect t.writing (fun () ->
                  match t.master with
                  | Closed -> `Gone
                  | Open master -> (
                      match Unix.single_write_substring master text at (String.length text - at) with
                      | exception Unix.Unix_error ((Unix.EINTR | Unix.EAGAIN | Unix.EWOULDBLOCK), _, _) -> `Full
                      | exception Unix.Unix_error _ -> `Gone
                      | written -> `Taken written))
            with
            | `Gone -> ()
            | `Taken written -> send text (at + written) Duration.zero
            | `Full ->
                let patience = Duration.of_seconds (Float.min 0.05 (Float.max 0.001 (2. *. Duration.to_seconds patience))) in
                Thread.delay (Duration.to_seconds patience);
                send text at patience
        in
        let rec next () = Option.iter (fun text -> send text 0 Duration.zero; next ()) (taken ()) in
        next ()
      in
      let wait () =
        let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _, status -> status in
        let code = Exit_status.code (Exit_status.of_unix (reap ())) in
        let cause =
          Mutex.protect t.lock (fun () ->
              let cause = match t.life with Asked_to_end -> Asked | Live | Reaped _ | Told _ -> By_itself in
              t.life <- Reaped { code; cause };
              cause)
        in
        let deadline = Unix.gettimeofday () +. 0.5 in
        let rec drained () =
          match Mutex.protect t.lock (fun () -> t.output) with
          | Drained -> ()
          | Flowing when Unix.gettimeofday () > deadline -> ()
          | Flowing ->
              Thread.delay 0.01;
              drained ()
        in
        drained ();
        Mutex.protect t.lock (fun () ->
            t.life <- Told { code; cause };
            List.iter (fun (_, heard) -> heard (Exit code)) t.watchers;
            t.watchers <- []);
        let signalled signal = Array.iter (fun member -> try Unix.kill member signal with Unix.Unix_error _ -> ()) (members pid) in
        let rec emptied deadline =
          match members pid with
          | [||] -> ()
          | _ when Unix.gettimeofday () > deadline -> signalled Sys.sigkill
          | _ ->
              Thread.delay 0.05;
              emptied deadline
        in
        signalled Sys.sigterm;
        emptied (Unix.gettimeofday () +. 3.);
        Guard.note `Ended pid
      in
      (match device with
      | Pipe -> ()
      | Terminal ->
          Unix.set_nonblock master;
          ignore (Thread.create type_ ()));
      ignore (Thread.create read ());
      ignore (Thread.create wait ());
      Ok t

let id t = t.id

let state life = match life with Live -> Running | Asked_to_end | Reaped _ -> Ending | Told { code; cause } -> Ended { code; cause }

let view t =
  Mutex.protect t.lock (fun () ->
      { id = t.id; title = t.title; program = t.program; cwd = t.cwd; pid = t.pid; started = t.started; size = t.size; state = state t.life; programs = max 0 (Array.length (members t.pid) - 1) })

let write t text =
  Mutex.protect t.lock (fun () ->
      match (t.device, t.output, t.life) with
      | Pipe, _, _ -> Error (`Session Not_a_terminal)
      | Terminal, Drained, _ | Terminal, _, (Reaped _ | Told _) -> Error (`Session Not_running)
      | Terminal, Flowing, (Live | Asked_to_end) ->
          Queue.push text t.typed;
          Condition.signal t.typing;
          Ok ())

let resize t size =
  Mutex.protect t.writing (fun () ->
      match (t.device, t.master) with
      | Pipe, _ | Terminal, Closed -> ()
      | Terminal, Open master ->
          (try resized master size with Unix.Unix_error _ -> ());
          Mutex.protect t.lock (fun () ->
              t.size <- size;
              Screen.resize t.screen size))

let screen t ~scrollback = Mutex.protect t.lock (fun () -> Screen.view t.screen ~scrollback)
let transcript t = Mutex.protect t.lock (fun () -> Screen.transcript t.screen)

let stop t ~signal =
  Mutex.protect t.lock (fun () -> t.life <- (match t.life with Live -> Asked_to_end | (Asked_to_end | Reaped _ | Told _) as other -> other));
  try Unix.kill (-t.pid) signal with Unix.Unix_error _ -> ()

let settle t ~until =
  let rec poll () =
    match Mutex.protect t.lock (fun () -> t.life) with
    | Told _ as told -> state told
    | (Live | Asked_to_end | Reaped _) as going when Unix.gettimeofday () > until -> state going
    | Live | Asked_to_end | Reaped _ ->
        Thread.delay 0.02;
        poll ()
  in
  poll ()

let finish t ~signal ~grace =
  stop t ~signal;
  match settle t ~until:(Unix.gettimeofday () +. grace) with
  | Ended _ as ended -> ended
  | Running | Ending ->
      stop t ~signal:Sys.sigkill;
      settle t ~until:(Unix.gettimeofday () +. 2.)

let watch t heard =
  Mutex.protect t.lock (fun () ->
      if Buffer.length t.replay > 0 then heard (Output (Buffer.contents t.replay));
      let watcher = t.next in
      t.next <- t.next + 1;
      (match t.life with Told { code; _ } -> heard (Exit code) | Live | Asked_to_end | Reaped _ -> t.watchers <- t.watchers @ [ (watcher, heard) ]);
      watcher)

let unwatch t watcher = Mutex.protect t.lock (fun () -> t.watchers <- List.filter (fun (other, _) -> other <> watcher) t.watchers)
