(** A conversation as a text file in git: one event per line, sorted by stamp and id, ending in a newline. Every line
    stands alone, so any union of two such files (git's [merge=union], both sides of a conflict, duplicates, any
    order) reads back as the union of their events; blank lines and conflict markers are skipped. *)

(** A line that is not an event, with its 1-based number. *)
type damage = { line : int; reason : reason }

and reason = Not_json of string | Not_event of Event.refusal

val write : Event.t list -> string
val read : string -> Event.t list * damage list
