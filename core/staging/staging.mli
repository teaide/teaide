(** An agent's changes as a staged diff carries them: text the person reads, and only a typed note for a binary or
    too large file, never its bytes. *)

(** The hunks of a diff, each side valid UTF-8 without NUL and at most [side] bytes, at most [total] bytes together,
    and the files left out of them. *)
type t = private { hunks : Protocol.hunk list; unshown : Protocol.unshown_file list }

(** The [+] and [-] lines of a hunk's unified diff. *)
type counts = { added : int; removed : int }

val side : int
val total : int
val of_changes : Tools.change list -> t
val counted : Protocol.hunk -> counts

(** The changes git would track in [root]: a project path that [.gitignore] or the excludes cover and that git does
    not already track is left out. Outside a repository every change is kept. *)
val trackable : root:string -> Tools.change list -> Tools.change list Lwt.t
