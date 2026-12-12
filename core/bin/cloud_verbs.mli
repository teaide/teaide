(** [teaide cloud …] (docs/cloud.md): the pseudo sign-in for local testing, the account's devices, and a loopback port
    to another of its cores; and the link a signed-in core keeps open. *)

val run : config:string -> Node.Cli.cloud -> Verbs.ending Lwt.t
val serve : config:string -> origin:string -> unit
