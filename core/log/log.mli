(** The project's append-only event log; [seq] is the 1-based position. *)

type t

type error =
  | Unreadable of string  (** The log file could not be opened or read; the system's report. *)
  | Out_of_order of { line : int; seq : int }  (** An event whose [seq] skips ahead of the line before. *)

(** What opening the log mended: the copy of the file kept before, and the lines dropped from it, each a stray whose
    [seq] an earlier line already holds (a second core appending alongside). *)
type mend = { backup : string; lines : int list }

(** The most bytes one line of the log holds. An event over it, or a line on open that is over it, not UTF-8, not
    JSON or not an event, is kept in [.teaide/log/set-aside/SEQ.line] and journaled as [log.set_aside] at its [seq]. *)
val cap : int

val open_ : dir:string -> (t, [> `Log of error ]) result
val mended : t -> mend option

(** Closes the file the log appends to; nothing may be appended after. *)
val close : t -> unit

(** Journals the body as valid UTF-8 (an invalid byte becomes U+FFFD) and returns the event as journaled. *)
val append : t -> session:Protocol.session_id -> Protocol.body -> Protocol.event
val last : t -> int
val since : t -> int -> Protocol.event list
val after : t -> int -> Protocol.event list Lwt.t

(** These events without the repeats of a widget's standing: of its installs, and of its first screens, only the first
    and the last stay. A page that folds them ends as it would on them all. *)
val settled : Protocol.event list -> Protocol.event list

(** The first event after [from] that [pick] takes. Cancelled, it is over at once, whatever the log does meanwhile. *)
val awaited : t -> from:int -> (Protocol.body -> 'a option) -> 'a Lwt.t
