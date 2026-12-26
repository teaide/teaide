(** Where a core listens and its launch secret, kept while the core rests so that a page left open finds it there again.
    The daemon hands it over in a private file, which the core reads once and removes. *)

type t = private { port : int; token : string }

val make : port:int -> token:string -> (t, [> `Seat of [ `Port of int | `Token ] ]) result
val variable : string
val hand : folder:string -> name:string -> t -> string
val taken : unit -> t option
