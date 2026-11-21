(** The [node] integration, answered by each core itself: the machine's projects and hosts through its daemon, and this
    project's worktrees (the main checkout, each goal's and each agent's) with their goals, agents, changes and threads.
    The Projects view, the palette, widgets and agents all reach it as tools. *)

val host : Integration.Hub.t -> project:string -> (unit, [> `Hub of Integration.Hub.problem ]) result
