(** A widget's command as the core runs it (docs/decisions.md, D111, D112): a one-shot terminal command or a typed
    project command runs {!Contained}, a long-lived shell is refused, anything else goes to the integration. *)

(** The answer a contained command is told in: [run_command]'s and [run_task]'s, [pty_run]'s transcript, or a typed
    project command's stdout and stderr. *)
type answer = Ran | Transcript | Typed of Project_command.call

(** A one-shot command a widget asked for, and how long it may run. *)
type order = { command : string; seconds : int; answer : answer }

type t =
  | Contained of order  (** What it writes is dropped for a read and staged for review for a change. *)
  | Task of { name : string; seconds : int }  (** [run_task]: contained once the project's task names its command. *)
  | Typed of Project_command.call  (** A project command, asked for in its own words and contained by its reach. *)
  | Refused of string  (** A long-lived shell, or typing into one: nothing contains it, so no widget starts it. *)
  | Passed  (** Not a command (a list, a screen, a stop): the integration answers it. *)

val of_bound : project:string -> Integration.Hub.bound -> t

(** Runs the order contained in [project]. For [Call_reads] whatever it wrote is dropped and named in the answer; for
    [Call_changes] it is staged as the widget's diff ([diff.staged], author the widget) and written to the project
    only once the person accepts it. *)
val run :
  Log.t ->
  session:Protocol.session_id ->
  widget:Protocol.widget_id ->
  project:string ->
  Protocol.call_reach ->
  order ->
  (Value.t, Value.t) result Lwt.t
