(** The ratchet of JSON that is written or taken apart by hand where [[@@deriving json]] should do it: counted per file, it may only fall. *)

(** Objects built in a file, and fields taken from JSON by their name. *)
type count = { built : int; taken : int }

(** The count of each file that has any, the file named from the repository's root. *)
type counts

(** A count that moved from the baseline. *)
type change =
  | Rose of { file : string; was : count; now : count }
  | Fell of { file : string; was : count; now : count }

(** Files whose JSON has no type of ours, each with the reason. *)
type allowances

val allowances : string -> (allowances, [> `By_hand of string ]) result
val baseline : string -> (counts, [> `By_hand of string ]) result
val counted : allowances -> (string * string) list -> (counts, [> `By_hand of string ]) result
val total : counts -> count
val changes : baseline:counts -> counts -> change list
val to_baseline : counts -> string
