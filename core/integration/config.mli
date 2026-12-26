(** The project's integrations, as [.teaide/integrations.json] describes them. *)

(** How a request to a remote MCP server proves who sends it. *)
type credential =
  | Anonymous
  | Bearer of string  (** [Authorization: Bearer] with this token. *)
  | Unset of string  (** A bearer token from this variable, which is set nowhere: the server is tried without it. *)
  | Kept of string  (** A bearer token the person gave as this variable, read from where its secrets are kept when it connects. *)
  | Oauth of Oauth.client

(** The secret an OpenAPI integration sends, and the variable teagent reads it from. *)
type token = { variable : string; value : string }

(** Text, or a secret the entry [needs], read only when its server starts. *)
type piece = Text of string | Secret of string

(** How the core reaches one integration. *)
type transport =
  | Stdio of { command : string; args : string list; env : (string * piece list) list }
  | Http of { url : string; credential : credential }  (** MCP over Streamable HTTP. *)
  | Sse of { url : string; credential : credential }  (** MCP over the legacy HTTP with server-sent events. *)
  | Openapi of { spec : string; base : string option; token : token option }  (** A URL or a file. *)

type error =
  | Unset_variables of string list  (** Set neither in the environment nor in the Keychain. *)
  | Unknown_transport of string
  | Unknown_auth of string
  | No_transport  (** The entry describes no way to run the side it picks. *)
  | No_list  (** The file has no [integrations] list. *)
  | Unknown_integration of string
  | Unknown_use of string

(** Which way an integration runs now. *)
type use =
  | Demo of (transport, [ `Config of error ]) result
  | Live of (transport, [ `Config of error ]) result
  | Off
  | Held  (** On in the file, and not started until the person trusts the folder. *)

(** What turning an integration on takes: secrets, where it lives, and its docs. *)
type live = { needs : string list; reach : string; docs : string }

type t = {
  name : string;
  title : string;
  category : string;
  use : use;
  sides : [ `Demo | `Live ] list;  (** The sides the entry describes. *)
  live : live;
}

val parse : lookup:(string -> string option) -> Yojson.Safe.t -> (t list, [> `Config of error ]) result
val choice : string -> ([ `Demo | `Live | `Off ], [> `Config of error ]) result
val chosen : name:string -> [ `Demo | `Live | `Off ] -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Config of error ]) result
val error_to_json : error -> Yojson.Basic.t
