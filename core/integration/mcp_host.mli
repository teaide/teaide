(** An MCP server the core runs for one turn of a CLI agent, such as Codex: it lists a surface and answers each call
    through what the turn [perform]s, so the agent's calls pass the same gates as a teagent program's. The agent
    reaches it through [teaide-mcp chat <socket>], which carries its stdio to the socket. *)

type t

(** What answers a call of the surface: the tool and its arguments, read once. *)
type perform = Surface.entry -> Yojson.Safe.t -> (Value.t, Value.t) result Lwt.t

(** The answer to one JSON-RPC message: [None] for a notification. *)
val answer : ?documents:(Json_rpc.t -> Json_rpc.t option) -> ?image:(Surface.entry -> Value.t -> (string * string) option) -> Surface.t -> perform -> Json_rpc.t -> Json_rpc.t option Lwt.t

(** A server listening on a new socket of the temporary folder, only for this user. *)
val opened : ?documents:(Json_rpc.t -> Json_rpc.t option) -> ?image:(Surface.entry -> Value.t -> (string * string) option) -> Surface.t -> perform -> (t, string) result Lwt.t

(** A server listening on a new socket, only for this user, that answers each JSON-RPC message as [answering] does:
    a remote room's core, through a room link, for an agent brought from this device. *)
val forwarding : (Json_rpc.t -> Json_rpc.t option Lwt.t) -> (t, string) result Lwt.t

(** The program and arguments that carry an agent's stdio to this server: [teaide-mcp chat <socket>], found next to
    the core. *)
val relay : t -> string * string list

(** Stops listening, ends every connection and removes the socket. *)
val closed : t -> unit Lwt.t
