(** The machine's daemon (a node, docs/network.md): the projects' registry, a core process per project, the control socket, ssh links to other machines. *)

val run : Home.t -> executable:string -> unit Lwt.t
val start : Home.t -> executable:string -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t
val attach : Home.t -> executable:string -> unit Lwt.t

(** Asks the daemon to stop and waits until it has. *)
val stop : Home.t -> Cli.cores -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t
