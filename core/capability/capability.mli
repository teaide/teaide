(** A capability a turn may lack and ask the person for while it works, from TeaIDE's catalogue. A turn reaches only
    what its place (a project, or General) remembers and what the person allowed in it; every other tool of the
    catalogue answers that it needs asking for. *)

(** Where a page is served from: a host and its port, such as [127.0.0.1:3000], or the file a [file:] address names. *)
module Origin : sig
  type t

  (** The file a [file:] address names, decoded as the browser reads it. *)
  val file : string -> string option

  val of_string : string -> t option
  val to_string : t -> string
end

type t =
  | Web  (** Searching the web and reading its pages. *)
  | Browser of Origin.t  (** The shared browser, on pages of one origin, signed in as the person. *)
  | Projects of string  (** Finding and opening projects under a folder approved for this session. *)
  | Server of { server : string; tool : string }  (** One tool of an MCP server the person set up for the runtime itself. *)
  | Github  (** Reading GitHub with [gh], outside the project's sandbox and signed in as the person. *)

val shown : t -> string
val to_protocol : t -> Protocol.turn_capability

(** A web address a turn may read: http or https, with a host. *)
module Url : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
  val shown : t -> string
end

(** A tool that needs a capability, its arguments read. *)
type tool =
  | Search of string  (** A web search for these words. *)
  | Fetch of Url.t  (** One page read as text. *)
  | Browse of { origin : Origin.t option; tool : string }  (** A browser tool; [origin] when it opens a page there. *)

(** A call of the model that concerns a capability: asking for one, or using a tool that needs one. *)
type call = Request of { capability : t; why : string } | Use of tool

(** Why a call is not a capability call TeaIDE can act on. *)
type error =
  | Not_a_capability_call  (** A tool of another integration. *)
  | Malformed of string  (** Its arguments are not what the tool takes, and why. *)
  | No_origin  (** The browser, with no page's origin. *)
  | Not_a_url of string

(** What the tools of [capabilities] and [web] take. *)
module Arguments : sig
  (** The catalogue, as a request names it. *)
  type offer = Web | Browser

  type request = { capability : offer; why : Derived.Words.t }
  type search = { query : Derived.Words.t }
  type page = { url : Derived.Words.t }

  val request : request Derived.arguments
  val search : search Derived.arguments
  val page : page Derived.arguments
  val request_to_json : request -> Yojson.Basic.t
end

val read : integration:string -> tool:string -> Yojson.Safe.t -> (call, error) result

(** What the person answered when a turn asked. *)
type reply =
  | Once  (** For the rest of this turn. *)
  | Always_here  (** For this turn and every later one in the same place. *)
  | Refused  (** Not now: the turn goes on without it. *)

val reply_of_protocol : Protocol.capability_reply -> reply
val reply_to_protocol : reply -> Protocol.capability_reply

(** What one turn may reach: what its place remembers, and what the person answered in it. *)
type standing

val standing : remembered:t list -> standing
val answered : standing -> t -> reply -> standing

(** Why a tool does not run now. *)
type refusal = Not_requested of t | Put_off of t | Not_any_page  (** A browser tool before any origin was allowed. *)

(** A tool the turn may run; holding one is the evidence that it may. *)
type allowed

val reach : standing -> tool -> (allowed, refusal) result
val allowed : allowed -> tool

(** What a request needs: the person's answer, or nothing more because the turn already has it or was told no. *)
type asking = Granted_already | Refused_already | Ask

val requested : standing -> t -> asking

val explained : refusal -> string

(** Capabilities the person always allows, per place (a project's key or General's), in [capabilities.json] of their
    TeaIDE config, mode 0600. *)
module Remembered : sig
  type error = Unwritable of { path : string; report : string }

  val read : place:string -> t list
  val keep : place:string -> t -> (unit, [> `Capability of error ]) result
end

(** The hosts a lane's contained run may reach over the network, each one the person allowed by its name. *)
module Network : sig
  (** A host name such as registry.npmjs.org: lowercase letters, digits, dots and hyphens, no port and no wildcard. *)
  module Host : sig
    type t

    val of_string : string -> t option
    val to_string : t -> string
  end

  type t

  val allowing : Host.t list -> t

  (** teagent's contained shell's [net] for [t]: each host by its exact name, and [teaide.invalid], which nothing reaches,
      so the shell's proxy always runs and reports the hosts it blocked. *)
  val net : t -> string list

  (** The hosts the report teagent puts at the end of a run's output says it blocked and [t] does not allow, each once. *)
  val blocked : t -> string -> Host.t list

  (** The hosts the person always allows for the lanes of a place, in [network.json] of their TeaIDE config, mode 0600. *)
  val remembered : place:string -> Host.t list

  val remember : place:string -> Host.t list -> (unit, [> `Capability of Remembered.error ]) result
end
