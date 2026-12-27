(** Readings of things that change, by key: of one key at most one runs at a time, and all who ask while it runs share
    the next, so each gets a reading that began after they asked. *)

type 'a t

val create : unit -> 'a t
val read : 'a t -> string -> (unit -> 'a Lwt.t) -> 'a Lwt.t
