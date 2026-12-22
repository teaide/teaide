(** A phone's shell beside a Mac's core: each side is the release it was built from ([VERSION]) and the stream
    protocol it speaks. Only the same release and protocol connect; otherwise the older side is named, releases
    ordered by their dotted parts (numbers by value, before words), the protocol deciding between equal releases. *)

(** One side of a phone's stream. *)
type side = { release : string; protocol : int }

(** What the two sides make of each other. *)
type t =
  | Matched  (** The same release and protocol: the stream opens. *)
  | Mac_older  (** The page says "Your Mac’s TeaIDE is older than this app". *)
  | App_older  (** The page says "This app is older than your Mac’s TeaIDE". *)

val protocol : int
val between : mac:side -> app:side -> t
