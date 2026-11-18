(** An adapter process alone in its process group. A watchdog in the group ends the group and the debuggees noted to it when
    this server goes away, even by SIGKILL. *)
type t = {
  pid : int;
  stdin : Unix.file_descr;
  stdout : Unix.file_descr;
  lifeline : Unix.file_descr;
  lock : Mutex.t;
  errors : string Queue.t;  (** The last lines the adapter printed to stderr. *)
  mutable noted : int list;  (** Debuggee processes outside the group. *)
  mutable watched : [ `Watched | `Released ];
}

let spawn ~cwd (invocation : Debug_adapter.invocation) =
  match
    let child_in, to_child = Unix.pipe ~cloexec:true () in
    let from_child, child_out = Unix.pipe ~cloexec:true () in
    let errors, child_err = Unix.pipe ~cloexec:true () in
    let watched, lifeline = Unix.pipe ~cloexec:true () in
    match Unix.fork () with
    | exception error ->
        List.iter Unix.close [ child_in; to_child; from_child; child_out; errors; child_err; watched; lifeline ];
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
              Unix.execv "/bin/sh"
                [|
                  "/bin/sh";
                  "-c";
                  "trap '' HUP INT TERM; pids=; while read pid; do pids=\"$pids $pid\"; done; kill -TERM 0 $pids 2>/dev/null; sleep 2; kill -KILL 0 $pids 2>/dev/null";
                |]
          | _ -> ());
          Unix.chdir cwd;
          Unix.dup2 ~cloexec:false child_in Unix.stdin;
          Unix.dup2 ~cloexec:false child_out Unix.stdout;
          Unix.dup2 ~cloexec:false child_err Unix.stderr;
          Unix.execv invocation.program (Array.of_list (invocation.program :: invocation.arguments))
        with _ -> Unix._exit 127)
    | pid ->
        List.iter Unix.close [ child_in; child_out; child_err; watched ];
        (pid, to_child, from_child, errors, lifeline)
  with
  | exception Unix.Unix_error (error, _, _) -> Error (`Process (invocation.program, error))
  | pid, stdin, stdout, errors, lifeline ->
      let t = { pid; stdin; stdout; lifeline; lock = Mutex.create (); errors = Queue.create (); noted = []; watched = `Watched } in
      let read () =
        let channel = Unix.in_channel_of_descr errors in
        let rec loop () =
          match In_channel.input_line channel with
          | None -> ()
          | Some line ->
              Mutex.protect t.lock (fun () ->
                  Queue.push (Terminal.Line.to_string (Terminal.Line.of_raw line)) t.errors;
                  if Queue.length t.errors > 50 then ignore (Queue.pop t.errors));
              loop ()
          | exception Sys_error _ -> ()
        in
        loop ();
        In_channel.close channel
      in
      let rec reap () = match Unix.waitpid [] pid with exception Unix.Unix_error (Unix.EINTR, _, _) -> reap () | _ -> () in
      ignore (Thread.create read ());
      ignore (Thread.create reap ());
      Ok t

let tail t =
  Mutex.protect t.lock (fun () -> List.find_opt (fun line -> String.trim line <> "") (List.rev (List.of_seq (Queue.to_seq t.errors))))

let note t pid =
  Mutex.protect t.lock (fun () ->
      if not (List.mem pid t.noted) then (
        t.noted <- pid :: t.noted;
        match t.watched with
        | `Watched -> ( try ignore (Unix.write_substring t.lifeline (string_of_int pid ^ "\n") 0 (String.length (string_of_int pid) + 1)) with Unix.Unix_error _ -> ())
        | `Released -> ()))

let announced t ~seconds =
  let deadline = Unix.gettimeofday () +. seconds in
  let chunk = Bytes.create 4096 in
  let rec read heard =
    match String.index_opt heard '\n' with
    | Some ending -> (
        let line = String.sub heard 0 ending and rest = String.sub heard (ending + 1) (String.length heard - ending - 1) in
        match
          Option.bind (String.rindex_opt line ':') (fun colon ->
              int_of_string_opt (String.trim (String.sub line (colon + 1) (String.length line - colon - 1))))
        with
        | Some port -> Some port
        | None -> read rest)
    | None -> (
        match Unix.select [ t.stdout ] [] [] (Float.max 0. (deadline -. Unix.gettimeofday ())) with
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> read heard
        | exception Unix.Unix_error _ -> None
        | [], _, _ -> None
        | _ -> (
            match Unix.read t.stdout chunk 0 (Bytes.length chunk) with
            | exception Unix.Unix_error _ -> None
            | 0 -> None
            | count -> read (heard ^ Bytes.sub_string chunk 0 count)))
  in
  let port = read "" in
  let drain () =
    let rec loop () = match Unix.read t.stdout chunk 0 (Bytes.length chunk) with exception Unix.Unix_error _ -> () | 0 -> () | _ -> loop () in
    loop ();
    try Unix.close t.stdout with Unix.Unix_error _ -> ()
  in
  ignore (Thread.create drain ());
  port

let stop t =
  let noted, watched =
    Mutex.protect t.lock (fun () ->
        let watched = t.watched in
        t.watched <- `Released;
        (t.noted, watched))
  in
  List.iter (fun pid -> try Unix.kill pid Sys.sigterm with Unix.Unix_error _ -> ()) noted;
  (try Unix.kill (-t.pid) Sys.sigterm with Unix.Unix_error _ -> ());
  match watched with `Watched -> ( try Unix.close t.lifeline with Unix.Unix_error _ -> ()) | `Released -> ()
