(** The core's only listener: shell files over HTTP and the event log over WebSocket, on 127.0.0.1 (and on one private
    LAN address when the owner opts in). *)

(** An HTTP request the organization's endpoints read. *)
type call = { meth : string; path : string; query : (string * string) list; headers : (string * string) list; body : string }

(** Their answer. *)
type page = { status : Status.named; headers : (string * string) list; body : string }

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
  veil : Team.Veil.t;  (** What of every message a guest never gets: the secrets the core found or holds. *)
}

(** Where a hand-written tool of TeaIDE's integrations is answered, and whether it changes something. *)
type placed = { integration : string; tool : string; access : Integration.Client.access }

(** The person's answer on the card an agent's changing call raises. *)
type allowed = Allowed | Declined

(** What the core's MCP endpoint serves beside the protocol's own tools (docs/mcp.md). [POST /mcp] on the loopback
    answers JSON-RPC as the person whose token the [Authorization: Bearer] header carries (the owner's launch token,
    or a member's own invite token), through the same checks as their page and their widgets; [GET /mcp] streams the
    session's notifications; [DELETE /mcp] ends it. *)
type mcp = {
  tools : unit -> Integration.Surface.t;  (** The hand-written tools of TeaIDE's integrations. *)
  placed : string -> placed option;  (** One of them, by its call name, such as [apps.new_app]. *)
  asked : said:string -> Protocol.consent_call -> allowed Lwt.t;  (** A consent card on the owner's page, saying [said]. *)
  resources : Mcp_server.resource list;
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
  owned :
    call:string -> integration:string -> tool:string -> arguments:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** A tool call from the owner's own shell, over the socket it opened as the owner: where the owner's ssh hosts
          lead is read without a card while it lasts. No agent, MCP client, widget or guest comes this way. *)
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Runs until the sender's next [source.watch] or until its socket closes. *)
  display : Display.t;  (** Each socket attaches to it as one compositor. *)
  reaches : Protocol.widget_id -> Display.reach;
      (** Whether a surface's frames may reach a member's socket: the owner's own sheets (a widget with an account right) never do. *)
  layouts : Layout.Store.t;  (** Arrangements, keyed by the socket's person and the device it names. *)
  team : team;
  standing : unit -> Trust.standing;  (** Whether the owner trusts this folder ([Trust]); asked on the owner's sockets until they do. *)
  folder : string;  (** The folder the trust is asked for. *)
  host : unit -> string;  (** The owner's name as guests read it: the cloud account's when signed in, else the system's, capitalised. *)
  trusted : unit -> (unit, Protocol.problem) result Lwt.t;  (** Records the owner's trust and starts what it lets run. *)
  secret : integration:string -> variable:string -> string -> (unit, Protocol.problem) result Lwt.t;
      (** Keeps a secret an integration needs in the Keychain and starts that integration live with it; owner only. *)
  use : integration:string -> [ `Demo | `Live | `Off ] -> (unit, Protocol.problem) result Lwt.t;
      (** Switches an integration to its demo, its live side or off; owner only. *)
  pages : (string * string) list;  (** Plain text the core serves by path besides the shell, such as [/llms.txt]. *)
  relay : here:(Protocol.command -> unit Lwt.t) -> reply:(Protocol.reply -> unit Lwt.t) -> Relay.t;
      (** A page's relays to the cores of other projects' chats; [here] runs a command for this core's own project. *)
  mcp : mcp;
}

(** The VAPID public key a browser subscribes with, and a sentence for the person when it is kept somewhere unusual. *)
type push_key = { key : string; note : string option }

(** This computer's TeaIDE account, as the owner's socket and the widgets they press drive it (docs/cloud.md). *)
type cloud = {
  sign_in : Protocol.cloud_way -> (Protocol.reply, Protocol.problem) result Lwt.t;  (** Answers [cloud.signing_in], or [cloud.signed_in] by name. *)
  stop : unit -> (unit, Protocol.problem) result;
  reopen : unit -> (unit, Protocol.problem) result Lwt.t;
  sign_out : unit -> (unit, Protocol.problem) result Lwt.t;
  revoke : string -> (unit, Protocol.problem) result Lwt.t;  (** A device of the account by its id. *)
  colleagues : unit -> Cloud_wire.Company.t option;
  company : Protocol.company_act -> (unit, Protocol.problem) result Lwt.t;
  here : by:string -> string option;
      (** While this core is signed in and linked, how an invite through the cloud names this Mac and who invited:
          [mac=<device>&box=<its public box key>&name=<its name>&by=<the inviter's name>], base64url, for the link's
          fragment. *)
  doors_changed : unit -> unit;  (** An invite was made: say the doors again. *)
}

(** Widgets' recordings from the owner's microphone: a step of a take the owner's device sends whose take is a clip, and a saved clip's
    WAV at a path the core signed, [/clips/<widget>/<clip>.wav?key=…], answered in byte ranges too. What a widget was let load from the
    network answers at [/media/<widget>/…?key=…] with a redirect to its URL. *)
type clips = {
  capture : take:string -> Protocol.dictation_step -> (unit, Protocol.problem) result option;
  play : path:string -> key:string -> (string, [ `Forbidden | `Missing ]) result;
  remote : path:string -> (Clips.Remote.t, [ `Forbidden ]) result;
}

(** The project's model settings: a command on them answered, and the models on offer asked for afresh. *)
type models = {
  handle : Protocol.command -> Protocol.reply option;
  offered : unit -> [ `Changed | `Same ] Lwt.t;
}

(** What the core does for a paired device's push notifications. *)
type notifier = {
  key : unit -> (push_key, string) result Lwt.t;  (** Read or made on the first ask, never at startup; or why push is off. *)
  subscribe : device:Protocol.device_id -> Yojson.Safe.t -> (unit, Protocol.problem) result;
  unsubscribe : device:Protocol.device_id -> endpoint:string -> unit;
  test : device:Protocol.device_id -> (unit, Protocol.problem) result Lwt.t;
}

(** [origin] is where the core listens, such as [http://127.0.0.1:52817]; [reach] how a phone reaches it now, and the
    origin it opens. *)
type started = {
  url : string;
  origin : string;
  reach : unit -> Protocol.reach * string;
  stopped : unit Lwt.t;
  relayed : Devices.Device.t -> Lwt_unix.file_descr -> unit Lwt.t;  (** Serves one connection from a paired phone through the cloud, already proved. *)
  invited : string -> Lwt_unix.file_descr -> unit Lwt.t;  (** Serves one connection of a guest through the cloud who proved this invite. *)
  keyed : string -> (string * Team.Invite.audience) option;  (** A live invite's secret digest and whom it lets in, by its id. *)
  doors : unit -> (string * string * float) list;  (** The live invites: id, secret digest, and when each runs out. *)
  redeem :
    bond:(Devices.Credential.t -> Devices.Registry.bond) ->
    code:string ->
    name:string ->
    ( Devices.Device.t * Devices.Credential.t,
      [ `Unpaired | `Refused of [ `Registry of Devices.Registry.refusal | `Name of Collab.Person.Name.refusal | `Pairing of Devices.Pairing.error ] ] )
    result;  (** Pairs a phone that proved a live code through the cloud; [`Unpaired] when this core has no pairing. *)
}

(** The person's Wi-Fi switch, and who to tell when this core's door opens or shuts. *)
type wifi = { switch : Devices.Wifi.t; moved : unit -> unit }

(** With [collab], [/collab/*] goes to the relay, and invited people and its remote origin may open [/ws]. With [pty], a
    WebSocket whose path it routes gets the same origin and token checks as [/ws], then goes to it. With [pairing],
    [/pair], [/device] and [/unpair] pair phones, a paired device's cookie opens every socket a token opens, and its
    sockets close when it is revoked. With [wifi], the core keeps the person's Wi-Fi door: while the switch is on it
    holds a second listener on that address, which admits only paired devices and pairing, or waits for it while another
    core holds it (it takes the door over within two seconds when that core stops); [wifi.set] from the owner turns
    the switch on or off for every core, and turning it off closes the listener and every connection through it. With [shots], [/shots/<id>.png] answers a screenshot's PNG to whoever a token or a paired cookie admits;
    with [attachments], [/attachments/<file>] answers a file attached to a chat (its media type and bytes) the same way.
    The shell's files come from [root]; what is gzipped of them is kept in [kept] between runs. *)
val start :
  ?callback:((string * string) list -> string Lwt.t) ->
  root:string ->
  kept:string ->
  log:Log.t ->
  ?collab:Collab.Relay.t ->
  ?pty:(path:string -> query:(string * string) list -> (Collab.Socket.t -> unit Lwt.t) option) ->
  ?linked:(Collab.Socket.t -> unit Lwt.t) ->
  ?pairing:Devices.Pairing.t ->
  ?wifi:wifi ->
  ?notifier:notifier ->
  ?cloud:cloud ->
  ?shots:(string -> string option) ->
  ?attachments:(string -> (string * string) option) ->
  ?clips:clips ->
  ?models:models ->
  ?seat:Resting.Seat.t ->
  ?needed:(unit -> Resting.Standing.t Lwt.t) ->
  commands ->
  started Lwt.t
