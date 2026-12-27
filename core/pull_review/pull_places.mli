(** Where GitHub takes comments on a file of a pull request: the lines its diff shows, on either side. *)

type t

(** Read from [git diff] of that one file, with three lines around each change. *)
val of_diff : string -> t

(** A line that takes a comment. *)
type placed = private Protocol.pull_line

val placed : t -> Protocol.pull_line -> placed option
