(** Where a project's conversations live: the main checkout of its git repository, which every linked worktree
    (an agent's under [.teaide/worktrees/]) resolves to through git's common directory; the project's identity, the
    same on every clone and host; and this checkout's own id. *)

(** [project] is derived from the repository's first root commit, so every clone and every host that holds the
    project computes the same one (a random one without git history); [checkout] is this folder's, made once. Both
    are kept in [.teaide/project.json]. *)
type identity = { project : Ulid.t; checkout : Ulid.t }

type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

val resolve : string -> string
val identity : home:string -> (identity, [> `Home of error ]) result

(** The id a folder's checkout has already; makes none. *)
val checkout : home:string -> Ulid.t option

val place : home:string -> string -> (Event.place, [> `Event of Event.refusal ]) result
