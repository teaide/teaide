(** One live connection to an MCP server. *)

type t

(** A variable's value for a server the core starts. *)
type value =
  | Plain of string
  | Hidden of string  (** A secret: the server gets it, and nothing the core reports of the server contains it. *)

(** Where a server runs and how the core reaches it. *)
type endpoint =
  | Process of { command : string; args : string list; env : (string * value) list; withheld : string list; cwd : string; path : string list }
  | Streamable of { url : string; bearer : string option }  (** Streamable HTTP. *)
  | Events of { url : string; bearer : string option }  (** The legacy HTTP with server-sent events. *)

(** Whether a tool only reads, from MCP's [readOnlyHint]; a tool without the hint changes. *)
type access = Reads | Changes

(** A tool: what it is called, what it does, whether it only reads, the JSON Schema of its arguments, and the shape of
    its answer when it declares one. *)
type tool = { name : string; about : string; access : access; schema : Yojson.Safe.t; answer : Schema.t option }

type error =
  | Missing_program of string  (** Found neither on the path nor next to the core. *)
  | Closed  (** The server's process or event stream ended. *)
  | Silent  (** No answer within 30 seconds, and none to a ping during a call. *)
  | Unauthorized of Oauth.challenge  (** HTTP 401, with what the server said about logging in. *)
  | Forbidden
  | Status of int
  | Malformed  (** The server answered something that is not JSON-RPC. *)
  | Server of { code : int; message : string }  (** A JSON-RPC error. *)
  | No_endpoint  (** The event stream never said where to post. *)
  | Tool_failed of { text : string; error : Yojson.Safe.t }
      (** The tool reported an error: its text, and the [error] of its structured content, or [null]. *)
  | Exited of { code : int; said : string }
      (** The server's process ended: its exit code and the end of its stderr, secrets blanked. *)

val connect : endpoint -> (t * tool list, [> `Client of error | `Http of Http.error ]) result Lwt.t
val call : t -> string -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Client of error | `Http of Http.error ]) result Lwt.t
val close : t -> unit Lwt.t

val ended : t -> error Lwt.t
val error_to_json : error -> Yojson.Basic.t
