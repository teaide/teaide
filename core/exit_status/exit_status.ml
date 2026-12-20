type signal = Hangup | Interrupt | Quit | Abort | Kill | Segfault | Pipe | Alarm | Terminate | Unnamed of int
type t = Exited of int | Signalled of signal

let named =
  [
    (Sys.sighup, Hangup); (Sys.sigint, Interrupt); (Sys.sigquit, Quit); (Sys.sigabrt, Abort); (Sys.sigkill, Kill); (Sys.sigsegv, Segfault);
    (Sys.sigpipe, Pipe); (Sys.sigalrm, Alarm); (Sys.sigterm, Terminate);
  ]

let of_unix = function
  | Unix.WEXITED code -> Exited code
  | Unix.WSIGNALED signal | Unix.WSTOPPED signal -> Signalled (Option.value ~default:(Unnamed signal) (List.assoc_opt signal named))

type shelled = Unfound | Ended of int

let of_shell = function 127 -> Unfound | ended -> Ended ended

let code = function
  | Exited code -> code
  | Signalled signal ->
      128 + (match signal with Hangup -> 1 | Interrupt -> 2 | Quit -> 3 | Abort -> 6 | Kill -> 9 | Segfault -> 11 | Pipe -> 13 | Alarm -> 14 | Terminate -> 15 | Unnamed _ -> 0)
