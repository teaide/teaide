(** [llms.txt]: the one page an LLM reads before it writes a TeaIDE app (docs/apps.md). It is made from the real
    sources, so it cannot drift: the outline of each library module an app imports (its exposed types, signatures and
    doc comments), the shape [app.json] parses, and the five examples of [examples/apps] whole, which a test builds
    and replays. The core serves it at [/llms.txt]; [docs/llms.txt] is the same page. *)

val page : string

val resources : Mcp_server.resource list
