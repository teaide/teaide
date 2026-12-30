let kept socket =
  Lwt_unix.set_close_on_exec socket;
  socket

let opened domain = kept (Lwt_unix.socket domain Unix.SOCK_STREAM 0)

let rec accepted listening =
  Lwt.try_bind
    (fun () -> Lwt_unix.accept listening)
    (fun (socket, from) -> Lwt.return (kept socket, from))
    (function
      | Unix.Unix_error ((ECONNABORTED | EMFILE | ENFILE | ENOBUFS | ENOMEM), _, _) ->
          Lwt.bind (Duration.sleep (Duration.of_ms 50)) (fun () -> accepted listening)
      | problem -> Lwt.fail problem)

let pair () =
  let ours, theirs = Lwt_unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
  (kept ours, kept theirs)
