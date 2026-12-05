(** How the panes of a split share its length: the person's sizes, kept by pane key, within each pane's bounds and
    adding up to the length whenever the bounds allow it. It runs natively in the property tests and through Melange
    in [x-split], so the browser and the tests run the same code. Until the person sizes them, the pixel panes beside a
    share give up room in proportion to their sizes, down to their least, until the shares are as wide as the widest of
    them, so a narrow window never squeezes its editor area under a dock. *)

(** How much a pane takes before the person drags it: a fixed number of pixels, or a share of what the others leave. *)
type extent = Pixels of int | Share of int

(** Whether a pane shows, or is folded away to nothing. *)
type fold = Open | Shut

(** How far a pane may grow. *)
type ceiling = Bounded of int | Unbounded

(** A pane as a program declared it; [least] and [ceiling] are pixels, and a ceiling under [least] counts as [least]. *)
type pane = { key : string; extent : extent; least : int; ceiling : ceiling; fold : fold }

(** Each pane's size by key, in the panes' order; a shut pane is 0. *)
type sizes = (string * int) list

val solve : length:int -> pane list -> kept:sizes -> sizes
val drag : pane list -> sizes -> handle:int -> by:int -> sizes
