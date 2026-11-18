(** Telemetry for a [teaide-mcp] server: each tool call is a span that continues the caller's trace. *)

val start : server:string -> unit

val call :
  server:string -> tool:string -> Yojson.Safe.t -> (unit -> (Yojson.Safe.t, Tool.failure) result) -> (Yojson.Safe.t, Tool.failure) result
