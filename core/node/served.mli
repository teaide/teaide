(** The [node] integration each core answers: the machine's projects and hosts through its daemon, and this project's worktrees with their threads. *)

val host : Integration.Hub.t -> project:string -> (unit, [> `Hub of Integration.Hub.problem ]) result
