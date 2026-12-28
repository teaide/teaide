(** The person's own ssh as a program: a master connection per host, commands and forwards through it; it never handles a password. *)

type t = private {
  target : Target.t;
  config : string option;
  jump : Target.t list;
  trust : Cli.trust;
  control : string;  (** The master's socket. *)
}

type error =
  | Host_key_unknown of { host : string }  (** known_hosts has no key for the host, and new keys are not trusted. *)
  | Host_key_changed of { host : string }  (** The host's key differs from the one known_hosts holds. *)
  | Auth_failed of { host : string; report : string }
  | Unreachable of { host : string; report : string }  (** The name does not resolve, or nothing answers. *)
  | Failed of { status : int; report : string }  (** Any other failure of ssh, with what it printed. *)

val make : Cli.remote -> control:string -> t
val master : t -> string list
val check : t -> string list
val exit : t -> string list
val forward : t -> local:string -> port:int -> string list
val run : t -> string -> string list
(** Whose end a status tells: the connection's, when ssh did not connect or was cut, or the command's it ran. *)
type ended = Connection | Command

val ended : Exit_status.t -> ended
val quote : string -> string
val classify : t -> status:int -> string -> error
val json_of_error : error -> Yojson.Safe.t
