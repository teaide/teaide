(** The days an audit samples, both ends included, the first never after the last. *)

type t = private { from : Day.t; until : Day.t }

type error = Unordered of { from : Day.t; until : Day.t }  (** The first day is after the last. *)

val make : from:Day.t -> until:Day.t -> (t, [> `Period of error ]) result

val month : year:int -> month:int -> t option

val this_month : now:float -> t
val last_month : now:float -> t

val latest : now:float -> int -> t option

val select : t -> ('a -> float) -> 'a list -> 'a list

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> t option
val explained : error -> string
