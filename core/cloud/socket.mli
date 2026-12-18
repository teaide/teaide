(** A WebSocket client for [/link], [wss] for an [https://] origin: text messages, the session in the [Authorization] header, never in the URL. *)

type t

type error =
  | Unreachable of string
  | Refused of { status : int; body : string }  (** The server answered the upgrade with this status. *)

val connect : Cloud_wire.Origin.t -> path:string -> authorization:string -> (t, [> `Socket of error ]) result Lwt.t
val send : t -> string -> unit Lwt.t
val receive : t -> string option Lwt.t
val close : t -> unit Lwt.t
