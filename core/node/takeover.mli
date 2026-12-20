(** Another TeaIDE's process that this person's TeaIDE may stop and take over: the process is this user's and runs a
    TeaIDE core or daemon. *)

type t

(** What the process runs. *)
type role = Core | Daemon

val of_process : pid:int -> role -> t option
val of_holder : Lock.holder -> t option
val stopped : project:string -> t -> unit Lwt.t
val ended : t -> unit Lwt.t
val terminated : t -> unit Lwt.t
