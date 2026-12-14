(** The [browser] integration (module [BrowserTools], MCP [browsertools__*]): the agent's hands on the project's
    shared browser. [open] needs the Browser capability of the page's origin; [read], [click], [type], [screenshot],
    [console] and [network] need it for some origin; [pins] and [resolve] need nothing. Each answer carries [step],
    [url] and [output], the action the chat shows. The agent's name comes in the argument [agent], which the core
    adds to every call. *)

val host : Integration.Hub.t -> Page.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
