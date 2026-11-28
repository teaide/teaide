(** What a folder's own [.gitignore] holds when TeaIDE makes the folder a git repository and it has none: dependencies,
    build output and secrets, so the first commit is the person's code and not what tools put next to it. *)

val write_if_missing : project:string -> (unit, [> `Project_ignores of string ]) result
