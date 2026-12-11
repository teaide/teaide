type steer = string -> (unit, string) result Lwt.t

(** What a turn asks: words with the local images that go with them, or Codex's own review of the working tree. *)
type operation = Prompt of { text : string; images : string list } | Review_working_tree

(** A turn on Codex's app server with Codex's own web search off and no MCP server of the person's: only TeaIDE's
    [tools], when given, a program and its arguments that Codex starts over stdio. *)
val turn :
  cwd:string ->
  model:string ->
  effort:string ->
  tools:(string * string list) option ->
  operation:operation ->
  heard:(Streaming.Event.t -> unit) ->
  control:(steer option -> unit) ->
  (Streaming.Reply.t, string) result Lwt.t
