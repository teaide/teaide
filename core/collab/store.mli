(** A document's updates in arrival order: in memory, and appended to [<dir>/<key>.ylog]. *)

type t

type error = Unreadable of string  (** The update log could not be read or written. *)

val open_ : dir:string -> Doc.t -> (t, [> `Store of error ]) result
val updates : t -> Update.t list
val state_vector : t -> State_vector.t
val append : t -> Update.t -> (unit, [> `Store of error ]) result
val close : t -> unit
