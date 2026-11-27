(** An sRGB colour as a browser computes it, and WCAG 2 contrast between two. *)

type t = private { red : float; green : float; blue : float; alpha : float }  (** Channels 0–255, alpha 0–1. *)

val make : red:float -> green:float -> blue:float -> alpha:float -> t
val of_css : string -> t option
val over : t -> t -> t
val contrast : t -> t -> float
val to_hex : t -> string
