(** An MCP server's tools as a typed teagent API module, so an agent's program calls an
    integration with types: a reading tool is a GET, a changing one a POST, every argument a
    query parameter, and the answer the result's JSON text. The calls never reach HTTP: the
    host answers them. *)

val api : module_name:string -> integration:string -> Client.tool list -> (Api.t, string) result
val arguments : Api.t -> Api.operation -> Value.t -> Yojson.Safe.t
