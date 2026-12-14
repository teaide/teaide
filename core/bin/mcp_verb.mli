(** [teaide mcp] (docs/mcp.md): TeaIDE's MCP server for an agent outside TeaIDE. The core serves it at [/mcp] on the
    loopback, as the person whose token comes with each request; this verb carries a client's stdio there, or prints
    the endpoint for a client that speaks streamable HTTP itself. *)

(** A core's MCP endpoint and the token a client presents to it. *)
type t

(** Why an address names no endpoint. *)
type refusal = Not_loopback of string | No_token of string

val of_address : string -> token:string option -> (t, refusal) result
val explained : refusal -> string

(** What a client needs to reach the endpoint over HTTP itself, and the lines that set up Claude Code, Codex and Cursor. *)
val shown : t -> project:string option -> Yojson.Safe.t

(** Answers MCP on stdin and stdout until stdin ends: each message goes to the core, its answer and the session's
    notifications come back. *)
val bridged : t -> unit Lwt.t
