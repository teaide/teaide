(** The core's only listener: shell files over HTTP and the event log over WebSocket, on 127.0.0.1 (and on one private
    LAN address when the owner opts in). *)

(** What the core does with a command other than [log.since]; [reply] reaches only the sender. *)
type commands = {
  handle : reply:(Protocol.reply -> unit Lwt.t) -> Protocol.command -> unit Lwt.t;
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Runs until the sender's next [source.watch] or until its socket closes. *)
  display : Display.t;  (** Each socket attaches to it as one compositor. *)
  layouts : Layout.Store.t;  (** Arrangements, keyed by the socket's person and the device it names. *)
  layers : string;  (** The person's layers of the workspace program, where Save layout as code writes. *)
  settle : Protocol.proposal_id -> verdict -> (unit, Protocol.problem) result;  (** A proposed layer, accepted or declined by the owner. *)
  answer : Protocol.access_id -> Protocol.access_answer -> note:string -> (unit, Protocol.problem) result;
      (** An access request the owner approves, allowed or denied. *)
  rule : Protocol.pull_id -> Protocol.pull_ruling -> (unit, Protocol.problem) result Lwt.t;
      (** The owner's ruling on a pull request in the review queue; runs in the background, so its consent card can be answered on the same socket. *)
}

(** What the person decides about a proposed layer. *)
and verdict = Accepted | Declined

(** What the core does for a paired device's push notifications. *)
type notifier = {
  key : unit -> string option;  (** The VAPID public key a browser subscribes with, when push works. *)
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
    pairing. *)
val start :
  ?callback:((string * string) list -> string Lwt.t) ->
  root:string ->
  log:Log.t ->
  ?collab:Collab.Relay.t ->
  ?pty:(path:string -> query:(string * string) list -> (Collab.Socket.t -> unit Lwt.t) option) ->
  ?pairing:Devices.Pairing.t ->
  ?lan:Devices.Lan.t ->
  ?notifier:notifier ->
  commands ->
  started Lwt.t
