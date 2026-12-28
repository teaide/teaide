(** Why a machine is not reached, in the person's words, read from what [teaide remote] and the daemon answer: the
    exit codes 10 to 13 of docs/dev.md, and the rest. Accept-new is offered for an unknown host key only. *)

(** Why TeaIDE is not on a machine it could run on. *)
type cause =
  | Stopped of string  (** The install ended early; what the machine said. *)
  | Damaged  (** What arrived is not the whole of it. *)
  | Unfetched of string  (** Neither machine could download it; why. *)

type t =
  | Unreachable of { host : string; report : string }  (** 10: ssh did not get through. *)
  | Key_unknown of { host : string }  (** 11: known_hosts has no key for it; trusting a new key may be offered. *)
  | Key_changed of { host : string }  (** 11: its key differs from the one known_hosts holds; never offered. *)
  | No_build of { remote : string option; fix : string }  (** 12: no TeaIDE build for its OS or processor. *)
  | Unpublished of { host : string; version : string; held : string option }  (** 12: this version has no release yet; the machine may hold another. *)
  | Not_installed of { host : string; cause : cause }  (** 12: there is a build for it, and it did not get there. *)
  | No_key of { host : string }  (** 13: ssh could not sign in with a key from the agent. *)
  | No_daemon  (** This project's core does not run under the daemon. *)
  | Refused of { code : string; report : string }  (** Anything else the daemon answered. *)

val of_json : host:string -> Yojson.Safe.t -> t
val explained : t -> string
val exit_code : t -> int
val to_json : t -> Yojson.Basic.t
