(** A connection to a core's [/ws], opened as the shell opens it, for tool calls and commands. *)

type t

type error =
  | Unreachable of string  (** Nothing listens there; the system's report. *)
  | Refused of string  (** The core answered the handshake with this status line: a wrong token or origin. *)
  | Closed  (** The connection ended before the answer came. *)
  | Silent  (** The core is connected and says nothing: it hangs. *)

val connect : heard:(Protocol.reply -> unit) -> port:int -> token:string -> (t, [> `Wire of error ]) result Lwt.t
val call : t -> integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Wire of error | `Refused of Protocol.problem ]) result Lwt.t
val command : t -> Yojson.Safe.t -> (unit, [> `Wire of error | `Refused of Protocol.problem ]) result Lwt.t
val post : t -> Yojson.Safe.t -> unit Lwt.t

(** Whether a call or a command still waits for its answer. *)
type awaited = Nothing | Answers

val awaited : t -> awaited

(** Ends the connection to a core that hangs: whatever waits is told [Silent]. *)
val silenced : t -> unit

val closed : t -> unit Lwt.t
val close : t -> unit Lwt.t
val json_of_error : error -> Yojson.Safe.t
