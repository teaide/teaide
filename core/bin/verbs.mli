(** The [teaide] verbs other than running a core: each speaks to this machine's daemon (started when needed), prints
    text or JSON, and ends with a typed exit code. *)

(** How a command ended; each has its own exit code. *)
type ending =
  | Done  (** 0 *)
  | Failed  (** 1: anything not below. *)
  | Usage  (** 2 *)
  | Daemon_unreachable  (** 3 *)
  | Not_found  (** 4: no such project, goal, agent or host. *)
  | Refused  (** 5: the core refused the tool or command. *)
  | Goal_failed  (** 6: the goal ended without completing. *)
  | Needs_person  (** 7: a headless run stopped at a question, diff or consent card. *)
  | Timed_out  (** 8 *)
  | Unsupported  (** 9: the tool does not exist in this build. *)
  | Ssh_failed  (** 10: ssh failed or the host is unreachable. *)
  | Host_key_unknown  (** 11: unknown or changed host key. *)
  | Binary_mismatch  (** 12: no matching TeaIDE build for the remote, or its install failed. *)
  | Auth_failed  (** 13 *)

val code : ending -> int
val run : Node.Cli.t -> ending Lwt.t
