(** A phone's shell beside a Mac's core: each side is the release it was built from ([VERSION]) and the stream
    protocol it speaks. The protocol alone decides whether they connect: the same protocol always does, whatever the
    releases, and the page may offer the newer app; a different protocol never does, and the side that speaks the lower
    one is named. Releases are ordered by their dotted parts (numbers by value, before words). *)

(** One side of a phone's stream. *)
type side = { release : string; protocol : int }

(** Which side's release is behind, between two that speak one protocol. *)
type drift =
  | Same  (** The same release. *)
  | App_behind  (** The page may offer the Mac's newer app; it never blocks. *)
  | Mac_behind  (** The Mac's release is older; nothing to offer the phone. *)

(** What the two sides make of each other. *)
type t =
  | Speaks of drift  (** The same protocol: the stream opens. *)
  | Mac_older  (** The Mac speaks a lower protocol: the page says "Your Mac’s TeaIDE is older than this app". *)
  | App_older  (** The app speaks a lower protocol: the page says "This app is older than your Mac’s TeaIDE". *)

val protocol : int
val between : mac:side -> app:side -> t
