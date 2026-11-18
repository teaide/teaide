(** The model that writes widgets, as [.teaide/model.json] names it. *)

type t

val read : project:string -> (t, [> `Model of Protocol.model_setup ]) result
val name : t -> string
val answer : t -> system:string -> string -> (string, [> `Model of Protocol.model_fault ]) result Lwt.t
