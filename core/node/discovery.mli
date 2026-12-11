(** Git repositories and TeaIDE projects under these roots, each searched this deep, whose folder or origin remote is
    called [name], a glob, in any case. *)
val named : roots:(string * int) list -> string -> string list

(** The URL of a repository's origin remote, from its [.git/config]. *)
val remote : string -> string option
