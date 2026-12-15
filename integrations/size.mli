(** A terminal's size in character cells. *)

(** A size as a client asked for it; what it left out is the default. *)
type asked = { cols : int option; rows : int option }

val asked_to_json : asked -> Yojson.Basic.t

type t = private { cols : int; rows : int }

val make : cols:int -> rows:int -> t option
val default : t
val of_asked : asked -> (t, [> `Size of asked ]) result
