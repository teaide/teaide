(** Where a project's conversations live: the main checkout of its git repository, which every linked worktree
    (an agent's under [.teaide/worktrees/]) resolves to through git's common directory, and the checkout's own id. *)

type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

val resolve : string -> string
val identity : home:string -> (Ulid.t, [> `Home of error ]) result
