(** The ratchet of meaning kept in strings where a variant or a type of ours should hold it: counted per file, it may only fall. *)

(** String literals matched on (a pattern), and string literals a value is compared against ([=], [<>], [String.equal],
    [String.starts_with ~prefix], [String.ends_with ~suffix]). *)
type count = { matched : int; compared : int }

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
