(** A connection to one core's [/ws], opened the way the shell opens it (the core's own origin and its token), that
    makes tool calls and sends commands. *)

type t

type error =
  | Unreachable of string  (** Nothing listens there; the system's report. *)
  | Refused of string  (** The core answered the handshake with this status line: a wrong token or origin. *)
  | Closed  (** The connection ended before the answer came. *)

val connect : port:int -> token:string -> (t, [> `Wire of error ]) result Lwt.t
val call : t -> integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Wire of error | `Refused of Yojson.Safe.t ]) result Lwt.t
val command : t -> Yojson.Safe.t -> (unit, [> `Wire of error | `Refused of Yojson.Safe.t ]) result Lwt.t
val closed : t -> unit Lwt.t
val close : t -> unit Lwt.t
val json_of_error : error -> Yojson.Safe.t
