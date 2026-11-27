(** What TeaIDE keeps in a project's [.teaide/] for this machine only: its log, conversations, layouts, worktrees and the like.
    Threads, workspace layers, rules and the agents' settings stay meant for git. *)

(** Writes [.teaide/.gitignore] so git leaves this machine's state alone, unless the project already has one. *)
val keep_out_of_git : project:string -> (unit, [> `Local_state of string ]) result
