(** A hybrid logical clock reading: wall milliseconds, and a counter that orders readings within one millisecond or
    behind a clock seen from another machine. A reading taken after seeing another is always later than it. *)

type t = private { time : int; count : int }

val zero : t
val make : time:int -> count:int -> t option
val next : t -> now:int -> t
val later : t -> t -> t
val compare : t -> t -> int
