(** The files of a project as git sees them: tracked, and untracked but not ignored by [.gitignore], the repository's
    [info/exclude] or the global excludes; never under [.git/] or [.teaide/]. Outside a repository, every regular file
    under folders that do not start with a dot and are not [_build], [node_modules], [_opam] or [target]. *)

(** Paths relative to the root, sorted. *)
val listed : string -> string list
