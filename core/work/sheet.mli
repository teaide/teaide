(** Events as a text file under version control: one per line, sorted, ending in a newline. Every line stands alone, so
    any union of two such files (a [merge=union] driver, both sides of a conflict, duplicates, any order) reads back as
    the union of their events; blank lines and conflict markers are skipped. *)

(** A line that is not an event, with its 1-based number. *)
type 'e damage = { line : int; reason : 'e reason }

and 'e reason = Not_json of string | Not_line of 'e

val write : to_json:('a -> Yojson.Safe.t) -> compare:('a -> 'a -> int) -> 'a list -> string
val read : of_json:(Yojson.Safe.t -> ('a, 'e) result) -> string -> 'a list * 'e damage list
