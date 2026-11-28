(** Workspace trust: whether this person lets TeaIDE run what a folder brings with it. Until they do, nothing from the
    folder runs: no integration program it names in [.teaide/integrations.json] (only TeaIDE's own file and git
    servers start), no [command] model from [.teaide/model.json], no toolchain from [_opam] or
    [.teaide/toolchain.json], no allow-list from [.teaide/agents.json], no builds, tests, debugger or language servers
    on its code. The decision is the person's ([<config>/trust.json], mode 0600), kept per folder (its real path) and
    root commit, with a fingerprint of the files that decide what runs; a change to any of them asks again. *)

(** Whether the folder may run what it brings; [Untrusted] names what trusting it would let run. *)
type standing = Trusted | Untrusted of string list

type error = Unwritable of { path : string; report : string }

val standing : project:string -> standing

(** Records the folder as it is now as trusted by this person. *)
val grant : project:string -> (unit, [> `Trust of error ]) result

(** Runs a write TeaIDE makes on the person's behalf to a file the fingerprint covers (switching an integration, the
    model setup): a folder trusted before the write stays trusted after it. *)
val rewrite : project:string -> (unit -> 'a) -> 'a

(** TeaIDE's own integration servers that read files and git and never run the folder's code; the only ones that
    start before the folder is trusted. *)
val inert : string list
