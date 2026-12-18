(** The [teaide] command line: what a list of arguments asks for, and the arguments that ask for it. *)

(** How a command prints its answer. *)
type output = Text | Json

(** Which machine and project a command is about: the host's key or alias, and a project id or folder. *)
type scope = { host : string option; project : string option }

(** A goal or an agent, by its id ([g3], [a7]). *)
type item = Goal of string | Agent of string

(** Who [send] speaks to: a question waiting for the person ([q12]), an agent ([a7]) or a goal's session ([g3]), whose
    follow-up goes on after any ending. *)
type recipient = To_question of string | To_agent of string | To_goal of string

(** What happens to the cores when the daemon stops: they end with it, or keep running for the next daemon to adopt. *)
type cores = End_cores | Keep_cores

(** [teaide daemon …]. *)
type daemon = Start | Stop of cores | Status | Run | Attach

(** What a headless run does when the goal waits for the person. *)
type person = Give_up | Keep_waiting

(** Whether ssh may trust a host key it has not seen before. *)
type trust = Known_hosts | Accept_new

(** The same, as a tool's [accept_new] says it. *)
type accept_new = Yes | No

val accept_new_of_json : Yojson.Basic.t -> accept_new
val accept_new_to_json : accept_new -> Yojson.Basic.t
val accept_new_jsonschema : Yojson.Basic.t
val trusting : accept_new option -> trust

(** [teaide remote …]: the destination, and how to reach and set up the TeaIDE there. *)
type remote = {
  target : Target.t;
  config : string option;  (** An ssh config file instead of the person's own. *)
  home : Remote_home.t option;  (** Where TeaIDE lives on the remote, relative to its home folder; [.teaide] by default. *)
  trust : trust;
  jump : Target.t list;  (** Hosts to jump through ([ssh -J]), besides any ProxyJump in the config. *)
  env : Remote_variable.t list;  (** Variables the remote daemon starts with. *)
}

(** Whether a command asks the person in the terminal, or takes their yes as given ([--yes]). *)
type consent = Ask_person | Assume_yes

(** How [teaide cloud connect] reaches the other core. *)
type route = Direct_first  (** Its direct candidates, then the relay. *) | Relay_only

(** How [teaide cloud login] signs in: by name on a server that allows it, or in the browser. *)
type login = By_name of Cloud_wire.Name.t | In_browser of Cloud_wire.Pending.way

(** [teaide cloud …]: signing in, the account's devices, and a loopback port to another core. *)
type cloud =
  | Login of { login : login; server : Cloud_wire.Origin.t; device : Cloud_wire.Name.t option }
      (** [device] names this core on the account; the host's name by default. *)
  | Devices of output
  | Revoke of { device : Cloud_wire.Name.t }
  | Connect of { device : Cloud_wire.Name.t; route : route }

(** What [teaide app remove] does with the app's data: keep it, delete it, or ask. *)
type keeping = Keep_data | Delete_data | Ask_about_data

(** [teaide app …]: packages, keys and the apps installed for the person (docs/store.md). *)
type app =
  | Pack of { folder : string; out : string option }
  | Keygen of { key : string option }  (** [--key FILE] keeps the key in that file instead of the Keychain. *)
  | Sign of { package : string; key : string option }
  | Install of { target : string; consent : consent }
  | Update of { name : string option; consent : consent }
  | Remove of { name : Apps.App.Name.t; data : keeping }
  | Publish of { package : string; store : string; title : string option; key : string option }
  | Listed

(** Which core [teaide mcp] attaches to: a project's on this machine, through the daemon (the current folder when
    none is named), or one at an address, such as a room's invite link. *)
type core = Of_project of string option | At of string

(** How [teaide mcp] serves: MCP over its own stdio, or the core's streamable HTTP endpoint printed to give a client. *)
type transport = Stdio | Http

(** Where [teaide core] gives its page: its address printed, or also opened in a browser window ([--window], and a bare
    [teaide]). *)
type page = Printed | In_window

type t =
  | Core of { project : string option; shell : string option; packs : string option; mode : Protocol.stack_mode; page : page }
      (** One core in the foreground, as before the daemon; [packs] is a folder of workspace packs besides the project's own;
          [--safe] runs the workspace program's starter alone. *)
  | Daemon of daemon
  | Open of { folder : string option; host : string option; output : output }
  | Close of { project : string; host : string option }
  | Ls of { scope : scope; output : output }
  | Run of { goal : string; scope : scope; timeout : int option; person : person; output : output }
  | Attach of { item : item; scope : scope; output : output }
  | Send of { recipient : recipient; text : string; scope : scope }
  | Logs of { item : item; scope : scope; output : output }
  | Wait of { goal : string; scope : scope; timeout : int option; output : output }
  | Stop of { item : item; scope : scope }
  | Permit of { consent : string; grant : Protocol.grant; scope : scope }
  | Threads of { worktree : string option; branch : string option; scope : scope; output : output }
  | Thread of { thread : string; scope : scope; output : output }
  | Usage of { scope : scope; output : output }
  | Sessions of { query : string option; scope : scope; output : output }
  | Rewind of { goal : string; scope : scope }
  | Remote of { remote : remote; output : output }
  | Hosts of output
  | Disconnect of { host : string }
  | Version of output
  | New_app of { name : Apps.App.Name.t; starter : Apps.Starter.t; within : string option }
      (** Makes an app's folder from the example of its kind, in the person's widgets folder or [within]. *)
  | Bundle of { out : string }  (** Writes this build as a tar, for a remote of this platform that cannot get it over ssh. *)
  | Mcp of { core : core; token : string option; transport : transport }
      (** TeaIDE's MCP server for an agent outside TeaIDE (docs/mcp.md), as the owner or as the member whose own token is
          given. *)
  | Bring of { link : string; project : string option; name : string option; email : string option }
      (** Links this device's TeaIDE to a room by its invite link, to bring an agent of the person's own there. *)
  | Evidence_export of { project : string; period : Evidence.Period.t; filters : Evidence.Pack.filters; format : Evidence.Export.format; out : string }
      (** Writes the evidence pack of a project's changes in a period, read from its journal with no core. *)
  | Evidence_verify of { pack : string; project : string option }
      (** Checks a pack against the journal it cites: the project it names, or [project]. *)
  | App of app
  | Cloud of cloud
  | Help

type error =
  | Unknown_verb of string
  | Unknown_flag of { verb : string; flag : string }
  | Missing_value of string  (** A flag given without its value. *)
  | Missing_argument of { verb : string; argument : string }
  | Extra_argument of string
  | Bad_value of { flag : string; value : string; expected : string }
  | Bad_id of { expected : string; given : string }

val parse : string list -> (t, [> `Cli of error | `Target of Target.error ]) result
val arguments : t -> string list
val usage : string
val json_of_error : error -> Yojson.Safe.t
