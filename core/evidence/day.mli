(** A calendar day in UTC, the unit an audit period is written in. *)

type t

(** The parts of a day, as a person writes them. *)
type view = { year : int; month : int; day : int }

val make : year:int -> month:int -> day:int -> t option

val of_string : string -> t option

val to_string : t -> string
val view : t -> view
val of_time : float -> t

val start : t -> float

val days : from:t -> t -> int

val add : t -> int -> t
