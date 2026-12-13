(** A source file cut at its top-level definitions, so two lanes' changes merge definition by definition where git's
    lines overlap: a definition only one side changed takes that side, one both changed alike is kept once, and one
    both changed apart is a conflict. A definition starts at a line in column 0 (a comment just above it goes with
    it) and runs to the next; an Elm signature and its equation are one. *)

type t

(** The languages whose files merge by definition. *)
type language = Ocaml | Elm

val language : string -> language option
val of_text : language -> string -> t
val to_text : t -> string

(** The names of the definitions [after] adds, changes or drops against [before]. *)
val changed : before:t -> after:t -> string list

type merged =
  | Merged of { text : string; ours : string list; theirs : string list }  (** The definitions each side brought. *)
  | Conflicted of string list  (** The definitions both sides changed apart. *)

val merged : language -> base:string -> ours:string -> theirs:string -> merged
