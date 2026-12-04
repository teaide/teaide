(** A program run to its end in the foreground, its standard error dropped. *)

(** How it ended: its exit code and what it printed. *)
type t = { code : int; out : string }

(** None when the program could not start. *)
val run : string -> string list -> t option
