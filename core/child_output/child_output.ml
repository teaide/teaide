type input = Inherit | Empty
type errors = Visible | Quiet

let read ~input ~errors program arguments consume =
  let null = Unix.openfile "/dev/null" [ Unix.O_RDWR; O_CLOEXEC ] 0 in
  let close fd = try Unix.close fd with Unix.Unix_error _ -> () in
  let reader, writer =
    match Unix.pipe ~cloexec:true () with
    | exception exn -> close null; raise exn
    | pipe -> pipe
  in
  let stdin = match input with Inherit -> Unix.stdin | Empty -> null in
  let stderr = match errors with Visible -> Unix.stderr | Quiet -> null in
  match Unix.create_process program (Array.of_list (program :: arguments)) stdin writer stderr with
  | exception exn -> List.iter close [ reader; writer; null ]; raise exn
  | pid ->
      close writer;
      close null;
      let rec wait () =
        match Unix.waitpid [] pid with
        | _, status -> status
        | exception Unix.Unix_error (EINTR, _, _) -> wait ()
      in
      let output () =
        match Unix.in_channel_of_descr reader with
        | exception exn -> close reader; raise exn
        | channel -> Fun.protect ~finally:(fun () -> In_channel.close_noerr channel) (fun () -> consume channel)
      in
      match output () with
      | value -> (wait (), value)
      | exception exn -> ignore (wait ()); raise exn
