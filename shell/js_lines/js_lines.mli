(** The ratchet of hand-written JavaScript (AGENTS.md): lines that are not blank, counted per file; they may only fall. *)

(** The count of each file that has any, the file named from the repository's root. *)
type counts

(** A file whose count moved from the baseline; a new file rose from 0, a removed one fell to 0. *)
type change = Rose of { file : string; was : int; now : int } | Fell of { file : string; was : int; now : int }

val counted : (string * string) list -> counts
val baseline : string -> (counts, [> `Js_lines of string ]) result
val changes : baseline:counts -> counts -> change list
val total : counts -> int
val to_baseline : counts -> string
