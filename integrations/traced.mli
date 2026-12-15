(** Telemetry for a [teaide-mcp] server: each tool call is a span that continues the trace it came [within], a W3C traceparent. *)

val start : server:string -> unit

val call :
  server:string -> tool:string -> within:string option -> (unit -> (Yojson.Basic.t, Tool.failure) result) -> (Yojson.Basic.t, Tool.failure) result
