(** A one-shot shell command run the way agents' shell runs (docs/decisions.md, D111): in a clone of the project
    under Seatbelt (bwrap on Linux), with no network, writing only its clone and a scratch folder that is its
    [$TMPDIR], with TeaIDE's private state and well-known secrets out of reach. Nothing it writes reaches the project
    on its own. *)

(** How the command ended. *)
type ending =
  | Exited of int  (** By itself, with this exit code; 126 when no sandbox could start, with why in the output. *)
  | Stopped of int  (** Killed after this many seconds. *)

(** What one run did. *)
type t = {
  output : string;  (** Stdout and stderr together, valid UTF-8, at most 200 KiB of it. *)
  printed : int;  (** How many bytes it printed in all. *)
  ending : ending;
  took : Duration.t;
  written : Tools.change list;  (** What it wrote to its copy of the project, ignored files left out; never on disk. *)
}

(** The project as a contained command sees it: [.teaide] withheld but for the files agents may read. *)
val workspace : project:string -> Tools.t

val run : project:string -> seconds:int -> string -> t Lwt.t
