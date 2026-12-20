(** The views a widget drew lately, each by the display version it went out as, so an event is read against the view
    the person pressed on, however often the widget drew since. *)
type t

val empty : t

(** The kept views, at most {!kept}, with the one drawn as [version] newest. *)
val drawn : version:int -> Value.t -> t -> t

(** How many views are kept. *)
val kept : int

(** What an event at a path of a view comes to. *)
type reading =
  | Message of Value.t  (** The message the control held in the view the event came from. *)
  | Gone  (** That view holds nothing there any more: a stale event, dropped without a word. *)
  | Refused of Live.error  (** The control is there, but does not take this event. *)

(** Reads [path] in the view drawn as [version] or, when that holds nothing there, the newest older one that does: the
    shell may still show the view before the one it names for a frame. An event that names no version, or one no
    longer kept, is read in the newest view. *)
val message : t -> Live.t -> version:int option -> Wire.step list -> Value.t list -> reading
