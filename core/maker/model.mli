(** The model that writes widgets, as [.teaide/model.json] names it. *)

type t

val read : project:string -> (t, [> `Model of string ]) result
val describe : t -> string
val answer : t -> system:string -> string -> (string, [> `Model of string ]) result Lwt.t
