(** A program on a pseudo-terminal the server owns, alone in its own terminal session: its output kept as a screen and a replay
    buffer, and handed to whoever watches. When the program ends, whatever it left in the session is killed; a guard process
    kills every session when the server exits, even on SIGKILL. *)

type t

(** What runs: the person's login shell, or a command through [/bin/sh -c]. *)
type program = Shell | Command of string

(** What the program's stdio is: a pseudo-terminal it draws on and takes keys from, or a pipe for its output with stdin from
    [/dev/null], for output that is parsed as text. *)
type device = Terminal | Pipe

(** Why a session ended: someone asked it to, or its program exited by itself. *)
type cause = Asked | By_itself

(** How a session stands: its program runs, it was asked to end or its last output still drains, or it ended with an exit code. *)
type state = Running | Ending | Ended of { code : int; cause : cause }

(** One consistent reading of a session. *)
type view = {
  id : string;
  title : string;
  program : program;
  cwd : string;
  pid : int;
  started : float;
  size : Size.t;
  state : state;
  programs : int;  (** How many programs run in it beside its first. *)
}

(** What a watcher hears: output bytes, and the exit code once the program ended. *)
type event = Output of string | Exit of int

type watcher

type error = Unstartable of Unix.error | Not_running | Not_a_terminal

val start :
  id:string ->
  ?title:string ->
  cwd:string ->
  env:(string * string) list ->
  device ->
  Size.t ->
  program ->
  (t, [> `Session of error ]) result
val id : t -> string
val view : t -> view
val write : t -> string -> (unit, [> `Session of error ]) result
val resize : t -> Size.t -> unit
val screen : t -> scrollback:int -> Screen.view
val transcript : t -> string list
val stop : t -> signal:int -> unit
val settle : t -> until:float -> state
val finish : t -> signal:int -> grace:float -> state
val watch : t -> (event -> unit) -> watcher
val unwatch : t -> watcher -> unit
