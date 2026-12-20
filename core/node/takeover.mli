(** Another TeaIDE's core on a project that this person's TeaIDE may stop and take the project from: the lock names
    its process, the process is this user's, and it runs a TeaIDE core. *)

type t

val of_holder : Lock.holder -> t option
val stopped : project:string -> t -> unit Lwt.t
