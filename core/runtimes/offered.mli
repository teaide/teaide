(** The models a program says it can answer with, asked of the program itself on this machine; no model is called. *)

(** Whether the program puts a model forward, or keeps it for those who ask for it by name. *)
type age = Current | Older

type t = { model : string; name : string; age : age }

(** Each model once, where it first stood and by the last name it was given: Claude Code lists its default first under no name of its own. *)
val distinct : t list -> t list

(** What Claude Code on this wire offers, by its answer to [initialize]; the wire is closed after it. *)
val claude : Wire.t -> (t list, Problem.t) result Lwt.t
