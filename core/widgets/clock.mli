(** A widget's clock ([Widget.every], [Widget.onFrame]) as the core lets its ticks in: never faster than every
    {!fastest} milliseconds, never while no one sees the widget, and never while the tick before is still being taken,
    whatever a page sends. *)

(** The shortest interval between two ticks of one widget, in milliseconds. *)
val fastest : int

(** An interval a widget asked for, bounded below by {!fastest}. *)
val interval : int -> int

(** One widget's clock: the last tick let in, and whether it is still being taken. *)
type t

val idle : t

(** Why a tick was held back. *)
type held =
  | Too_soon  (** Within {!fastest} of the last tick let in. *)
  | Unseen  (** No one has the widget on screen: hidden, off screen or closed. *)
  | Busy  (** The tick before is still being taken. *)

(** What became of a tick: let in, the clock now busy until {!taken}, or held back. *)
type tick = Let_in of t | Held of held

val ticked : t -> sight:Protocol.visibility -> at:float -> tick

(** The tick let in was taken: the clock is free again. *)
val taken : t -> t
