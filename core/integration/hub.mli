(** The integrations the core runs: their connections and logins, the data widgets read from
    them, the call modules widgets act through, and the [Integration] module that turns them on.
    [untrusted] names the calls whose answers are text from outside, which may carry instructions
    (R-T142): every integration's, by its call module ([github], [api.Github]), but TeaIDE's own
    and those that answer from this machine. *)

type t

(** Failures of the hub itself. *)
type problem =
  | Unknown_integration of string
  | Unavailable of string  (** Not connected now. *)
  | Untrusted of string  (** Held until the person trusts the folder. *)
  | Needs_login of { integration : string; url : string }
  | Needs_secrets of { integration : string; variables : string list }
  | Not_waiting of string  (** Asked to log in to an integration that waits for no login. *)
  | Unknown_call of string
  | Bad_argument of string  (** The call got an argument of another shape. *)
  | Not_built of string  (** teagent refused the generated module, with its reason. *)
  | Not_listening  (** The core's server never said where it listens, so no login can come back. *)
  | Not_opened of int  (** [open] exited with this code instead of opening the browser. *)
  | Unwritable of string  (** The integrations file could not be read or written. *)
  | Crashed of string  (** An exception, as OCaml prints it. *)
  | Not_needed of { integration : string; variable : string }  (** A secret the integration does not declare it needs. *)

(** Every way reaching an integration can fail, tagged by the module that failed. *)
type error =
  [ `Config of Config.error
  | `Client of Client.error
  | `Http of Http.error
  | `Oauth of Oauth.error
  | `Keychain of Keychain.error
  | `Vault of Vault.error
  | `Openapi of Openapi.error
  | `Yaml of Yaml.error
  | `Hub of problem ]

(** Why a tool cannot be reached, with what was asked for. *)
type missing = No_integration of string | Not_connected of string | No_tool of { integration : string; tool : string }

(** A tool as a widget reaches it: its integration's title, the module and function it is called through, and what MCP says of it. *)
type reach = { title : string; module_name : string; call : string; tool : Client.tool }

(** How the integration behind a call module stands while it does not answer. *)
type absent =
  | Connecting of string  (** Starting, restarting, or waiting for a login or secrets; its title. *)
  | Switched_off of string  (** Off; its title. *)
  | Held of string  (** Not started until the person trusts the folder; its title. *)
  | Unlinked of { title : string; report : string }  (** It failed to connect. *)

(** A call of a program bound to the integration that answers it: what the consent card shows, and the call itself. *)
type bound = {
  integration : string;
  tool : string;
  arguments : Yojson.Safe.t;
  access : Client.access;
  side : [ `Demo | `Live ];  (** A demo integration answers from made-up data. *)
  answered_by : [ `Core | `Server ];
      (** The core answers the call on this machine ([Hub.host]), or an integration's own server (MCP, OpenAPI). *)
  touches : Touch.t;  (** What the call opens of the person's files, checked by {!gated} when it runs. *)
  run : unit -> (Value.t, Value.t) result Lwt.t;
}

(** An integration the person has not connected for this project: its name, title, category and call module. *)
type unconnected = { name : string; title : string; category : string; module_name : string; standing : standing }

(** What a program gets from an unconnected integration. *)
and standing =
  | Demo_double  (** Its calls compile and answer made-up data. *)
  | No_calls  (** Off, failed, or waiting for a login or secrets. *)

(** A tool the core answers itself: what it offers, what a call opens of the person's files ({!Touch}), and how it
    answers arguments with a result or a coded error. Nothing runs it but {!gated}. *)
type served

(** A tool from what it offers, what a call of it opens, and how it answers. *)
val served : Client.tool -> touches:(Yojson.Safe.t -> Touch.t) -> (Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t) -> served

val offered : served -> Client.tool

(** A tool that takes a derived type: its schema, its reading and its refusal of what does not fit are the type's.
    [given] is the whole of what came, for what the core adds itself, such as who calls; [answer] is the schema of its
    answer, which types the widgets' calls; [touches] what a call opens of the person's files. *)
val typed :
  ?answer:Yojson.Basic.t ->
  name:string ->
  about:string ->
  touches:('a -> Touch.t) ->
  Client.access ->
  'a Derived.arguments ->
  ('a -> given:Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t) ->
  served

(** Who a call runs for: where its paths are placed, and how the person is asked before a private read. *)
type guard = { ground : Shell_reach.ground; ask : Touch.asked -> Touch.answer Lwt.t }

(** Runs calls under this guard: the agent's turn, a question or a widget sets the card it asks through. *)
val guarded : guard -> (unit -> 'a Lwt.t) -> 'a Lwt.t

(** Runs calls for a chat working in this folder: a server's tool that takes [cwd] runs there when none is given. *)
val working_in : string -> (unit -> 'a Lwt.t) -> 'a Lwt.t

(** Runs a call the owner's own shell made over its socket: while it runs, where the owner's ssh hosts lead
    ({!Touch.Ssh_hosts}) is read without a card; everything else is guarded as before. *)
val owners_own : (unit -> 'a Lwt.t) -> 'a Lwt.t

(** The door itself, for an effect the hub does not serve (a sealed shell's line): what it touches is placed on the
    guard's ground, and a private read waits for the guard's card or answers [refused]. *)
val checked : project:string -> Touch.t -> refused:'e -> (unit -> ('a, 'e) result Lwt.t) -> ('a, 'e) result Lwt.t

(** The one door every served tool runs through: what the call touches is placed on the guard's ground, and a private
    read waits for the guard's card; with no guard it is refused. *)
val gated : project:string -> served -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t

(** Module names a call module never takes: Dartea's core modules and TeaIDE's widget library. *)
val reserved : string list

(** The Elm module an integration is called through: its name in CamelCase, with [Tools] after a reserved name. *)
val module_name : string -> string
val function_name : string -> string

val start : project:string -> path:string list -> t
val near : string -> string list
val clipped : string -> int -> string
val serving : t -> origin:string -> unit
val callback : t -> (string * string) list -> string Lwt.t
val devices : t -> Device.t list
val absent : t -> module_name:string -> absent option
val generation : t -> int
(** An integration as the source [integrations] lists it. *)
module Summary : sig
  (** Where its link stands. *)
  type link

  (** A tool it offers. *)
  type tool

  type t = private {
    name : string;
    title : string;
    category : string;
    mode : string;
    modes : string list;
    link : link;
    module_ : string;
    notes : string list;
    needs : string list;
    reach : string;
    docs : string;
    tools : tool list;
  }

  val link_to_json : link -> Yojson.Basic.t
end

val summaries : t -> Summary.t list
val read : t -> string list -> (string * Yojson.Safe.t) list
val keep : t -> string list -> unit
val tool : t -> integration:string -> tool:string -> (reach, [> `Hub of missing ]) result

val changing : t -> string -> reach list
val answer : t -> name:string -> Value.t -> (Value.t, Value.t) result Lwt.t option
val apis : t -> Api.t list

(** The integrations of others that are not connected for real: neither live nor brought by an app. *)
val unconnected : t -> unconnected list

(** The tools of every connected integration but the [skipped] ones, as each transport offers them to a model. *)
val surface : t -> skipped:string list -> Surface.t

val untrusted : t -> string list
val bound : t -> name:string -> Value.t -> bound option
val host :
  t ->
  name:string ->
  title:string ->
  category:string ->
  changed:(unit -> unit Lwt.t) ->
  served list ->
  (unit, [> `Hub of problem ]) result

(** Takes back what [host] offered under this name. *)
val unhosted : t -> name:string -> unit

(** A server an installed app brings: the integration it serves as, its title, how it is reached, the secrets it
    needs, the folder it starts in and the folder its secrets are kept in. *)
type brought = { name : string; title : string; transport : Config.transport; needs : string list; folder : string; keeps : string }

val bring : t -> brought -> unit
val withdraw : t -> string -> unit
val choose : t -> integration:string -> [ `Demo | `Live | `Off ] -> (unit, error) result Lwt.t

val keep_secret : t -> integration:string -> variable:string -> string -> (unit, error) result Lwt.t

(** Reads [.teaide/integrations.json] again and restarts what changed; until the folder is trusted ([Trust]) only
    TeaIDE's own inert servers start. *)
val reload : t -> unit Lwt.t

(** Starts the named integrations again, those not off, so their servers read the project's toolchain anew. *)
val restarted : t -> string list -> unit

(** Sets what the core says on an integration's card, such as a language server it cannot find. *)
val noted : t -> integration:string -> string list -> unit
val changed : t -> unit Lwt.t

(** Whether anyone is there to see what the sources say: nobody there, a source is read once and not again. *)
type attention = Watched | Unwatched

val attention : t -> attention
val attend : t -> attention -> unit
val connected : t -> unit Lwt.t
val secrets : t -> string list Lwt.t
val call : t -> integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, error) result Lwt.t

(** As [call], as another person: through a connection of its own made with their secret, the variable set in the
    environment of a server the core starts, or the bearer token of a remote one. *)
val call_as : t -> integration:string -> secret:string * string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, error) result Lwt.t
val problem : integration:string -> tool:string -> error -> Protocol.problem
val error_to_json : error -> Yojson.Basic.t
val said : error -> string
