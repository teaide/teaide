(** A headless terminal: the text a program's output leaves on a screen, and the lines that scrolled off it. *)

type t

(** Which screen the program draws on: the main one, which scrolls into the history, or the alternate one of full-screen programs. *)
type buffer = Main | Alternate

(** A 1-based cell position. *)
type cursor = { row : int; column : int }

(** The screen as text: each row without trailing blanks, the cursor, and the last lines of history. *)
type view = { size : Size.t; lines : string list; cursor : cursor; buffer : buffer; scrollback : string list }

val create : Size.t -> t
val feed : t -> string -> unit
val resize : t -> Size.t -> unit
val view : t -> scrollback:int -> view
val transcript : t -> string list
