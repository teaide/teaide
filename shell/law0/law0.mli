(** Law 0's ratchet (docs/design/DESIGN.md §14): what the shell lays out on its own, counted per file, may only fall. *)

(** What is counted: a class that is not Carbon's, a style attribute, a raw div or span in a view, a line of our CSS, and
    a native [title] attribute anywhere in [src], [Ui] included (C-COMP-4: a Carbon tooltip instead), or a [title]
    property outside [Ui], where only a Carbon component's own property may take it; and a sized Carbon component drawn
    without its size (C-COMP-1). *)
type metric =
  | Own_class
  | Style
  | Div
  | Span
  | Css
  | Title
  | Unsized

(** A place that may write markup or CSS of its own: a module, a folder of modules, one top-level function, or a stylesheet
    admitted as a closed set. *)
type allowance

(** Counts per metric and file, the file named as under the shell's folder ([src/Chrome.elm], [www/shell.css]). *)
type counts

(** A count that moved from the baseline. *)
type change =
  | Rose of { metric : metric; file : string; was : int; now : int }
  | Fell of { metric : metric; file : string; was : int; now : int }

val allowances : string -> (allowance list, [> `Law0 of string ]) result
val baseline : string -> (counts, [> `Law0 of string ]) result
val view : allowance list -> file:string -> string -> counts
val css : allowance list -> file:string -> string -> counts
val union : counts list -> counts
val total : metric -> counts -> int
val changes : baseline:counts -> counts -> change list
val to_baseline : counts -> string
val metric_name : metric -> string
