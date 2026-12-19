(** The ratchet of meaning kept in strings where a variant or a type of ours should hold it: counted per file, it may only fall. *)

(** String literals matched on (a pattern), string literals a value is compared against ([=], [<>], [String.equal],
    [String.starts_with ~prefix], [String.ends_with ~suffix]), and the arms of a match or a function that print a
    constructor of ours as a string literal ([Reads -> "reads"]), which its derived codec and [[@name]] say once. *)
type count = { matched : int; compared : int; printed : int }

(** The count of each file that has any, the file named from the repository's root. *)
type counts

(** A count that moved from the baseline. *)
type change =
  | Rose of { file : string; was : count; now : count }
  | Fell of { file : string; was : count; now : count }

(** Files whose strings are other people's words or formats, each with the reason. *)
type allowances

val allowances : string -> (allowances, [> `By_string of string ]) result
val baseline : string -> (counts, [> `By_string of string ]) result
val counted : allowances -> (string * string) list -> (counts, [> `By_string of string ]) result
val total : counts -> count
val changes : baseline:counts -> counts -> change list
val to_baseline : counts -> string
