(** The ratchet of meaning kept in bare numbers where a unit or a type of ours should hold it: counted per file, it may only fall. *)

(** Number literals a type should hold: [scaled], a 1000 that turns seconds into milliseconds or back ([* 1000],
    [/. 1000.]); [statuses], an HTTP status from 100 to 599 that a value is compared against or matched on; [labelled], a
    number given as is to an argument named for a unit or a limit ([~timeout:20.], [~seconds:5], [~port:8080]). *)
type count = { scaled : int; statuses : int; labelled : int }

(** The count of each file that has any, the file named from the repository's root. *)
type counts

(** A count that moved from the baseline. *)
type change =
  | Rose of { file : string; was : count; now : count }
  | Fell of { file : string; was : count; now : count }

val baseline : string -> (counts, [> `By_number of string ]) result
val counted : (string * string) list -> (counts, [> `By_number of string ]) result
val total : counts -> count
val changes : baseline:counts -> counts -> change list
val to_baseline : counts -> string
