(** A program run to its end in the foreground, its standard error dropped, its output read a line at a time and never
    held whole. *)

(** How it ended: its exit code and what its lines came to. *)
type 'a t = { code : int; out : 'a }

(** None when the program could not start. *)
val folded : string -> string list -> ('a -> string -> 'a) -> 'a -> 'a t option
