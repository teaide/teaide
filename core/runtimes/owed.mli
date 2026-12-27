(** The answer TeaIDE owes to a question a runtime waits on. *)

(** Why there is no answer of anybody's. *)
type lack = Turn_over | Broke of exn

(** Sends exactly one answer: the one the work gives or, when it breaks or [over] comes first, [otherwise]'s. *)
val answered : over:unit Lwt.t -> send:('answer -> unit Lwt.t) -> otherwise:(lack -> 'answer) -> (unit -> 'answer Lwt.t) -> unit

val explained : lack -> string
