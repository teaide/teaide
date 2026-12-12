(** The core's only listener: shell files over HTTP and the event log over WebSocket, on 127.0.0.1 (and on one private
    LAN address when the owner opts in). *)

(** An HTTP request the organization's endpoints read. *)
type call = { meth : string; path : string; query : (string * string) list; headers : (string * string) list; body : string }

(** Their answer. *)
type page = { status : string; headers : (string * string) list; body : string }

(** The organization's layer: who comes in ([door]); carrying out a ruling by a person holding the right to rule
    ([judge]: diffs, layer proposals, access requests, pull requests); connecting a person's own GitHub (answers their
    login); where Save layout as code writes a person's layers; the sign-in ([/sso/*]) and deprovisioning ([/scim/*])
    endpoints; which surface a person's compositor is shown for one it asks (their own desktop). *)
type team = {
  door : Team.Door.t;
  judge : Team.Permit.t -> Protocol.command -> (Protocol.info, Protocol.problem) result Lwt.t;
  github : Team.Member.t -> token:string -> (string, Protocol.problem) result Lwt.t;
  layers : Team.Member.t -> string;
  surface : Team.Member.t -> string -> string;  (** The surface a person's compositor is shown for one it asks: their own desktop. *)
  web : origin:string -> call -> page option Lwt.t;
}

(** What the core does with a command other than [log.since]; [reply] reaches only the sender. Every command is
    checked against the sender's role first ([not_permitted]). [runs] carries out a command as the sender, with the
    sender's own rights, and answers what their socket would get: how a widget they press acts for them. *)
type commands = {
  handle :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    Protocol.command ->
    unit Lwt.t;
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Runs until the sender's next [source.watch] or until its socket closes. *)
  display : Display.t;  (** Each socket attaches to it as one compositor. *)
  layouts : Layout.Store.t;  (** Arrangements, keyed by the socket's person and the device it names. *)
  team : team;
  standing : unit -> Trust.standing;  (** Whether the owner trusts this folder ([Trust]); asked on the owner's sockets until they do. *)
  folder : string;  (** The folder the trust is asked for. *)
  trusted : unit -> (unit, Protocol.problem) result Lwt.t;  (** Records the owner's trust and starts what it lets run. *)
  secret : integration:string -> variable:string -> string -> (unit, Protocol.problem) result Lwt.t;
      (** Keeps a secret an integration needs in the Keychain and starts that integration live with it; owner only. *)
  use : integration:string -> [ `Demo | `Live | `Off ] -> (unit, Protocol.problem) result Lwt.t;
      (** Switches an integration to its demo, its live side or off; owner only. *)
  pages : (string * string) list;  (** Plain text the core serves by path besides the shell, such as [/llms.txt]. *)
  relay : here:(Protocol.command -> unit Lwt.t) -> reply:(Protocol.reply -> unit Lwt.t) -> Relay.t;
      (** A page's relays to the cores of other projects' chats; [here] runs a command for this core's own project. *)
}

(** The VAPID public key a browser subscribes with, and a sentence for the person when it is kept somewhere unusual. *)
type push_key = { key : string; note : string option }

(** This computer's TeaIDE account, as the owner's socket and the widgets they press drive it (docs/cloud.md). *)
type cloud = {
  sign_in : string -> (Protocol.reply, Protocol.problem) result Lwt.t;  (** By name; answers [cloud.signed_in]. *)
  sign_out : unit -> (unit, Protocol.problem) result Lwt.t;
  revoke : string -> (unit, Protocol.problem) result Lwt.t;  (** A device of the account by its id. *)
}

(** What the core does for a paired device's push notifications. *)
type notifier = {
  key : unit -> (push_key, string) result Lwt.t;  (** Read or made on the first ask, never at startup; or why push is off. *)
  subscribe : device:Protocol.device_id -> Yojson.Safe.t -> (unit, Protocol.problem) result;
  unsubscribe : device:Protocol.device_id -> endpoint:string -> unit;
  test : device:Protocol.device_id -> (unit, Protocol.problem) result Lwt.t;
}

(** [origin] is where the core listens, such as [http://127.0.0.1:52817]. *)
type started = { url : string; origin : string; stopped : unit Lwt.t }

(** With [collab], [/collab/*] goes to the relay, and invited people and its remote origin may open [/ws]. With [pty], a
    WebSocket whose path it routes gets the same origin and token checks as [/ws], then goes to it. With [pairing],
    [/pair], [/device] and [/unpair] pair phones, a paired device's cookie opens every socket a token opens, and its
    sockets close when it is revoked. With [lan], a second listener on that address admits only paired devices and
    pairing. With [shots], [/shots/<id>.png] answers a screenshot's PNG to whoever a token or a paired cookie admits;
    with [attachments], [/attachments/<file>] answers a file attached to a chat (its media type and bytes) the same way. *)
val start :
  ?callback:((string * string) list -> string Lwt.t) ->
  root:string ->
  log:Log.t ->
  ?collab:Collab.Relay.t ->
  ?pty:(path:string -> query:(string * string) list -> (Collab.Socket.t -> unit Lwt.t) option) ->
  ?pairing:Devices.Pairing.t ->
  ?lan:Devices.Lan.t ->
  ?notifier:notifier ->
  ?cloud:cloud ->
  ?shots:(string -> string option) ->
  ?attachments:(string -> (string * string) option) ->
  ?models:(Protocol.command -> Protocol.reply option) ->
  commands ->
  started Lwt.t
