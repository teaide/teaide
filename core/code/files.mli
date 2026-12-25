(** The files of a project as git sees them: tracked, and untracked but not ignored by [.gitignore], the repository's
    [info/exclude] or the global excludes; never under [.git/] or [.teaide/]. Outside a repository, every regular file
    under folders that do not start with a dot and are not [_build], [node_modules], [_opam] or [target]. *)

(** Paths relative to the root, sorted. *)
val listed : string -> string list

(** The first so many of them; no file after those is looked at. *)
val first : int -> string -> string list

(** The most bytes of a file that are read whole: 1 MB. *)
val most_read : int

(** A file's text, none when it does not read or is over [most_read]. *)
val text : string -> string -> string option
