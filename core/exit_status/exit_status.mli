(** How a process ended, read once from [Unix.process_status]: OCaml numbers signals below zero ([Sys.sigkill] is -7),
    so a signal goes by its name here, and only {!code} turns it into the shell's [128 + n]. *)

(** A signal by its POSIX name; any other keeps OCaml's own number. *)
type signal = Hangup | Interrupt | Quit | Abort | Kill | Segfault | Pipe | Alarm | Terminate | Unnamed of int

type t = Exited of int | Signalled of signal  (** Killed, or stopped, by the signal. *)

val of_unix : Unix.process_status -> t

(** The status as a shell gives it in [$?]: the exit code, or 128 plus the signal's POSIX number (128 for an unnamed one). *)
val code : t -> int

(** What a shell's [$?] tells: it found no such program, or the program ended with this code. *)
type shelled = Unfound | Ended of int

val of_shell : int -> shelled
