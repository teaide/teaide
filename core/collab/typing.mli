(** Who is typing in which chat, as the relay last heard it: in memory only, never in the log, and each person's
    typing lapses [window] seconds after the relay last heard it unless they say it again. *)

type t

val window : float
val empty : t
val heard : t -> Person.t -> at:float -> string option -> t
val current : t -> at:float -> (Person.t * string) list
val lapses : t -> at:float -> float option
