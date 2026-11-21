(** The machine's daemon, one per person and machine: the registry of projects; a core process per project that it
    starts, watches, restarts, and adopts after a restart of its own; the control protocol on its Unix socket; and the
    links to other machines' daemons over the person's ssh, with a loopback proxy per remote project for the browser.
    Align with docs/network.md: a machine running a daemon is a node. *)

val run : Home.t -> executable:string -> unit Lwt.t
val start : Home.t -> executable:string -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t
val attach : Home.t -> executable:string -> unit Lwt.t
