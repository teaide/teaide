(** TeaIDE's tools, defined once for every way a model reaches them: the call modules a teagent program calls, and
    the MCP server a CLI agent such as Codex lists. Both come from the same tools of the hub's integrations. *)

(** One tool: the name a teagent program calls it by ([node.start_work]), the name MCP lists it under
    ([node__start_work]), and the tool as its integration offers it. *)
type entry = private { call : string; mcp : string; tool : Client.tool }

(** The tools of a turn, each MCP name once. *)
type t

(** The teagent call of a tool of the integration called through [module_name]. *)
val call_name : module_name:string -> string -> string

(** The tools of these integrations, each given with the module it is called through. *)
val of_integrations : (string * Client.tool list) list -> t

val entries : t -> entry list

(** Only the tools of the integrations called through these modules. *)
val keeping : modules:string list -> t -> t

(** The tool as MCP's [tools/list] answers it. *)
val listed : entry -> Mcp_wire.Tool.t

(** Why an MCP [tools/call] is no call of the surface. *)
type error = No_name | Unknown of string | Not_an_object of string

(** The tool an MCP [tools/call]'s parameters name, and its arguments. *)
val called : t -> Mcp_wire.Call.t -> (entry * Yojson.Safe.t, error) result
