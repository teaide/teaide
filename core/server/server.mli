(** The core's only listener: shell files over HTTP and the event log over WebSocket, on 127.0.0.1. *)

(** What the core does with a command other than [log.since]; [reply] reaches only the sender. *)
type commands = { handle : reply:(Protocol.reply -> unit Lwt.t) -> Protocol.command -> unit Lwt.t }

type started = { url : string; stopped : unit Lwt.t }

val start : root:string -> log:Log.t -> commands -> started Lwt.t
