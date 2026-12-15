(** An MCP tool generated from a protocol command the widget library sends: its name ([Call.tool]), the schema's one-line description and the derived JSON Schema of the command's payload. *)

type t = private { name : string; call : Call.t; about : string; input : Yojson.Safe.t }

val all : t list
val named : string -> t option

(** The tool as MCP's [tools/list] answers it. *)
val listed : t -> Mcp_wire.Tool.t

(** The protocol command of the tool's kind its arguments make. *)
val command : t -> Yojson.Safe.t -> (Protocol.command, [> `Protocol of Protocol.fault ]) result
