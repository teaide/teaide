(** What one side of a link does at once, each work by its number. A work that is over leaves at once, wherever it stood. *)

type t

(** Runs a work only when it is its turn in the queue and it is still wanted. *)
type in_turn = Lwt_mutex.t -> (unit -> unit Lwt.t) -> unit Lwt.t

val create : unit -> t

(** Begins a work; [failed] hears what it raised. *)
val kept : t -> failed:(exn -> unit Lwt.t) -> int -> (in_turn -> unit Lwt.t) -> unit

val over : t -> int -> unit

(** Ends every work, and waits until each has left. *)
val ended : t -> unit Lwt.t
