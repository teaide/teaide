(** The core's only listener: shell files over HTTP and the event log over WebSocket, on 127.0.0.1. *)

(** What the core does with a command other than [log.since]; [reply] reaches only the sender. *)
type commands = {
  handle : reply:(Protocol.reply -> unit Lwt.t) -> Protocol.command -> unit Lwt.t;
  watch : sources:string list -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
      (** Runs until the sender's next [source.watch] or until its socket closes. *)
}

(** [origin] is where the core listens, such as [http://127.0.0.1:52817]. *)
type started = { url : string; origin : string; stopped : unit Lwt.t }

(** With [collab], [/collab/*] goes to the relay, and invited people and its remote origin may open [/ws]. With [pty], a
    WebSocket whose path it routes gets the same origin and token checks as [/ws], then goes to it. *)
val start :
  ?callback:((string * string) list -> string Lwt.t) ->
  root:string ->
  log:Log.t ->
  ?collab:Collab.Relay.t ->
  ?pty:(path:string -> query:(string * string) list -> (Collab.Socket.t -> unit Lwt.t) option) ->
  commands ->
  started Lwt.t
