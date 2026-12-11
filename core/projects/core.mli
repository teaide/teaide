(** Where a project's core listens on this machine: its loopback port and the token its sockets need. *)

type t = private { port : int; token : string }

(** Which core runs a chat's project: the one asked, or another one on this machine. *)
type route = Here | There of t

val of_daemon : Yojson.Safe.t -> t option
