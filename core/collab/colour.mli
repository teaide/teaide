(** A person's colour: one of the tags of Carbon's palette. *)

type t = Purple | Teal | Cyan | Magenta | Green | Blue | Red | Gray

val nth : int -> t
val to_string : t -> string
val of_string : string -> t option
val hex : t -> string
