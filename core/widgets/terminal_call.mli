(** A widget's call to the terminal integration as the core runs it (docs/decisions.md, D111): a one-shot command
    runs {!Contained}, a long-lived shell is refused, anything else goes to the integration as before. *)

(** The answer a contained command is told in: [run_command]'s and [run_task]'s, or [pty_run]'s transcript. *)
type answer = Ran | Transcript

(** A one-shot command a widget asked for, and how long it may run. *)
type order = { command : string; seconds : int; answer : answer }

type t =
  | Contained of order  (** What it writes is dropped for a read and staged for review for a change. *)
  | Task of { name : string; seconds : int }  (** [run_task]: contained once the project's task names its command. *)
  | Refused of string  (** A long-lived shell, or typing into one: nothing contains it, so no widget starts it. *)
  | Passed  (** Not a command (a list, a screen, a stop): the integration answers it. *)

val of_bound : Integration.Hub.bound -> t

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
