(** The process this daemon or core lives with, named by [TEAIDE_LIVES_WITH]: a test run or a preview, which may be
    killed before it can stop what it started. *)
type t

val given : unit -> t option
val ended : t -> unit Lwt.t
