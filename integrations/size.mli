(** A terminal's size in character cells. *)

type t = private { cols : int; rows : int }

val make : cols:int -> rows:int -> t option
val default : t
val of_arguments : Yojson.Safe.t -> (t, [> `Size of Yojson.Safe.t ]) result
