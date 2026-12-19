(** A WebSocket the relay accepted: the RFC 6455 handshake, then whole messages in and out. *)

type t

(** A complete message, after reassembling fragments. *)
type message = Binary of string | Text of string

(** How the relay ends a socket: normally, or so that y-websocket stops reconnecting (code 4400). *)
type ending = Done | Refused

val accept : key:string -> Lwt_io.input_channel -> Lwt_io.output_channel -> t Lwt.t
val receive : t -> message option Lwt.t
val send : t -> message -> unit Lwt.t
val close : t -> ending -> unit Lwt.t
val respond : Lwt_io.output_channel -> Status.named -> unit Lwt.t
