let kept socket =
  Lwt_unix.set_close_on_exec socket;
  socket

let opened domain = kept (Lwt_unix.socket domain Unix.SOCK_STREAM 0)
let accepted listening = Lwt.map (fun (socket, from) -> (kept socket, from)) (Lwt_unix.accept listening)

let pair () =
  let ours, theirs = Lwt_unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
  (kept ours, kept theirs)
