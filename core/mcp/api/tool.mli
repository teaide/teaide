(** An MCP tool generated from a protocol command the widget library sends: its name ([Call.tool]), the schema's one-line description and the JSON Schema of the command's payload. *)

type t = private { name : string; call : Call.t; about : string; input : Yojson.Safe.t }

val all : t list
val named : string -> t option

(** The tool as MCP's [tools/list] answers it. *)
val listed : t -> Yojson.Safe.t

(** The protocol command the tool's arguments make: [{kind, payload}]. *)
val command : t -> Yojson.Safe.t -> Yojson.Safe.t

(** The JSON Schema of a payload field's type, every record and variant written out. *)
val shape : Schema.ty -> Yojson.Safe.t
