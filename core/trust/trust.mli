(** Workspace trust: whether this person lets TeaIDE run what a folder brings with it. Until they do, nothing from the
    folder runs: no integration program it names in [.teaide/integrations.json] (only TeaIDE's own file and git
    servers start), no MCP server of its [.mcp.json], no [command] model from [.teaide/model.json], no toolchain from [_opam] or
    [.teaide/toolchain.json], no allow-list from [.teaide/agents.json], no builds, tests, debugger or language servers
    on its code. The decision is the person's ([<config>/trust.json], mode 0600), kept per folder (its real path) and
    root commit, with a fingerprint of what would run (the list the person was shown, the toolchain file, [_opam] and
    [.venv]); a change to any of it asks again, a change to anything else (a budget in [agents.json]) does not. *)

(** Whether the folder may run what it brings; [Untrusted] names what trusting it would let run. *)
type standing = Trusted | Untrusted of string list

type error = Unwritable of { path : string; report : string }

(** Whether the person put off running the folder's code earlier in this turn. *)
type earlier = Unasked | Put_off

(** What an agent's command needs before it runs: nothing, when it only reads or the folder is trusted; the person's
    yes; or nothing more this turn, when they put it off. *)
type gate = Runs | Asks | Refused

val gate : standing -> earlier -> string -> gate

val standing : project:string -> standing

val config : unit -> string

(** Records the folder as it is now as trusted by this person. *)
val grant : project:string -> (unit, [> `Trust of error ]) result

val preset : project:string -> (unit, [> `Trust of error ]) result

(** Runs a write TeaIDE makes on the person's behalf to a file the fingerprint covers (switching an integration, the
    model setup): a folder trusted before the write stays trusted after it. *)
val rewrite : project:string -> (unit -> 'a) -> 'a

(** TeaIDE's own integration servers that read files and git and never run the folder's code; the only ones that
    start before the folder is trusted. *)
val inert : string list

val shown : string list -> string
