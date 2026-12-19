(** The ratchet of meaning kept in bare values that neither the ratchet of strings nor the one of numbers counts: counted per
    file, it may only fall. *)

(** What a count is of. *)
type column =
  | Strings
      (** A string literal [List.mem] or [List.assoc] looks for, under [Some] or in a tuple compared against, given to a
          partial [( = )], inside a computed [~prefix], at the head of a ["key:" ^] key, or a split matched by position. *)
  | Chars  (** A char literal matched on or compared against. *)
  | Units  (** A bare number given to a sleep or a timeout, where a [Duration.t] says its unit. *)
  | Bools  (** A [true] or [false] given to a function, where a variant names the choice. *)
  | Derivable  (** A hand-written [equal] or [compare], or a hand list of constructors, which a deriver writes. *)

type count = { strings : int; chars : int; units : int; bools : int; derivable : int }

(** The count of each file that has any, the file named from the repository's root. *)
type counts

(** A count that moved from the baseline. *)
type change =
  | Rose of { file : string; was : count; now : count }
  | Fell of { file : string; was : count; now : count }

(** Files and folders whose values in one column are other people's syntax, such as a lexer's chars, each with the reason. *)
type allowances

val all_of_column : column list
val string_of_column : column -> string
val allowances : string -> (allowances, [> `By_value of string ]) result
val baseline : string -> (counts, [> `By_value of string ]) result
val counted : allowances -> (string * string) list -> (counts, [> `By_value of string ]) result
val total : counts -> count
val changes : baseline:counts -> counts -> change list
val to_baseline : counts -> string
