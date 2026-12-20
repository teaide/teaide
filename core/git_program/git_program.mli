(** The git program, the one way TeaIDE runs it: git is looked up on the PATH before each run, so a machine
    without git gets [Not_installed] as an answer and never an exception. [located] is that lookup over a given
    PATH; [run] and [read] run git with the arguments after [git]. *)

(** Why git did not run. *)
type error = Not_installed  (** No git program on the PATH. *)

(** What a run of git ended with: its status and what it wrote. *)
type ran = { status : Unix.process_status; out : string; err : string }

val explained : error -> string
val located : string option -> (string, [> `Git_program of error ]) result
val run : ?cwd:string -> ?env:(string * string) list -> ?input:string -> string list -> (ran, [> `Git_program of error ]) result Lwt.t

val read :
  input:Child_output.input ->
  errors:Child_output.errors ->
  string list ->
  (In_channel.t -> 'a) ->
  (Unix.process_status * 'a, [> `Git_program of error ]) result
