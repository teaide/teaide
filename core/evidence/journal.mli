(** A project's journal read without changing it, each event with its exact line. *)

type t

type error = Unreadable of string  (** The journal file could not be read; the system's report. *)

val path : project:string -> string

val read : string -> (t, [> `Journal of error ]) result
val of_lines : string list -> t
val events : t -> Protocol.event list

val line : t -> int -> string option

val upto : t -> int -> t

val last : t -> int
val explained : error -> string
