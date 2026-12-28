(** The machines this core reaches over the person's own ssh (docs/collaboration.md, "Machines"). Connecting asks
    this machine's daemon to connect ([teaide remote] underneath: the person's ssh, agent and known_hosts, never a
    password), then mounts the folder there in [Servers.Mounts] as [/<alias>], the alias as typed ([/build-box]), with
    a handle named in lowerCamelCase apart from it ([buildBox]; R-T182), answered by the remote daemon over that
    connection (List, Read, Stat, Search, Write, Remove, Commit; writes reach it only through a commit the person
    approved, all files of it or none). The mount answers [Unavailable] while the link is down, and the core watches the
    daemon so the mount, its card and the journal ([mount.offline], [mount.online]) follow the link. *)

type t

(** Where a machine stands: being connected, mounted as [mount] and answering, mounted but unreachable now, or not
    connected and why. *)
type state = Connecting | Connected of { mount : string } | Offline of { mount : string; why : string } | Failed of Node.Failure.t

(** A machine asked for from here: its alias, the destination ssh is given, the folder served, what agents may do
    there, the daemon's key for it, where it stands, and how many of each request its mount sent. *)
type machine = private {
  alias : string;
  target : string;
  path : string;
  access : Protocol.machine_access;
  key : string;
  state : state;
  asked : (string * int) list;
}

(** What connecting asks for: a host or an ssh alias, the folder (the home folder when left out), a host to jump
    through, whether a new host key may be trusted, and what agents may do. *)
type wish = { host : string; path : string option; jump : string option; trust : Node.Cli.trust; access : Protocol.machine_access }

(** [every] is how often the daemon is asked where the links stand. *)
val create : ?every:Duration.t -> Log.t -> session:Protocol.session_id -> project:string -> socket:string option -> Servers.Mounts.t -> t
val connect : t -> wish -> (machine, [> `Machine of Node.Failure.t ]) result Lwt.t
val disconnect : t -> string -> (unit, [> `Machine of Node.Failure.t ]) result Lwt.t
val machines : t -> machine list
val known : t -> Known.t list
val to_json : machine -> Yojson.Safe.t

(** What agents may do on a machine, as a call says it. *)
type access = Reads | Writes

(** What [machine.connect] takes; the folder, the jump and the rest are optional. *)
type connecting = { host : Derived.Words.t; path : string option; jump : string option; accept_new : Node.Cli.accept_new option; access : access option }

val connecting_of_json : Yojson.Basic.t -> connecting
val connecting_to_json : connecting -> Yojson.Basic.t

(** The host, the folder and the access an agent's call of it names; with no host, the person names the machine. *)
val approached : Yojson.Safe.t -> (string option * string option * Protocol.machine_access, Yojson.Safe.t) result
val host : t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
