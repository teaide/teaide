(** The index of a project's files ([Files]): each file's hash (of its extension and text), its outline read
    lexically, and the symbols a language server gave for that text. It is a SQLite file, [ROOT/.teaide/index/code-1.db]
    ([Database]), and what it holds is read from there when asked, never kept in memory. A refresh reads again only the
    files whose size, time or content changed; what a text gives is kept by its hash, so the same text in a worktree is
    not read again. Bounded: the first 20 000 files by path, and a file over 1 MB is listed with nothing read from it;
    past 20 000 the rest are not in the index (nor the map, nor symbol queries), while [Search] still reads them. *)

(** The index of one folder. *)
type t

(** Symbols a language server gave for a file's text, and the server's name. *)
type served = { server : string; symbols : Symbol.t list }

(** A file: its outline (none for a language the map does not read, or over 1 MB) and its symbols once a server gave them. *)
type entry = { path : string; outline : Outline.t option; served : served option }

(** What a list of files says of one: its module, how many definitions its outline has, and the server that gave its symbols. *)
type file = { path : string; module_name : string option; definitions : int; server : string option }

(** Where a definition was read from: the file's outline, or a language server by its name. *)
type source = Lexical | Server of string

(** Where a name is defined: the name with its case, its file and line, its kind, the server's detail or the outline's
    signature, and where that came from. *)
type definition = { name : string; path : string; line : int; kind : string; detail : string; source : source }

(** Where the index is kept: in its folder, or in a temporary file gone with the program. *)
type place = On_disk | Temporary

(** Why a change was not written: the system's report. The index is as it was. *)
type error = Unwritable of string

(** The folder's index as it was left; nothing is read from the project until [refreshed]. *)
val opened : place -> string -> t

(** The index of another folder, kept with this one, so that a text both have is read once. *)
val grafted : t -> onto:string -> t

(** Brings the index to what the folder's files say now, and drops what no folder that still exists has. *)
val refreshed : t -> (unit, [> `Index of error ]) result

val root : t -> string

(** Sorted by path. *)
val files : t -> file list

val entry : t -> string -> entry option

(** Files in a language a server may read and not yet given symbols, each with its hash, by path. *)
val unserved : t -> (string * string) list

(** The symbols a server gave for files whose hashes were these; a file with another hash now stays as it is. *)
val served : t -> (string * Symbol.file) list -> (unit, [> `Index of error ]) result

(** Where the name is defined, the last part of a dotted name ([Index.opened] is [opened], files of [Index] first):
    the definitions that match it with its case, else without; implementations before interfaces, then by path and line. *)
val definitions : t -> string -> definition list

(** The files that define a name like this one, its case aside, at their top level, one for each definition. *)
val defining : t -> string -> string list

(** Files by how much their symbols have to do with the text: 3 for a file that defines it, 2 for one whose symbols
    have it in their name. Files with none are left out. *)
val relevance : t -> string -> (string * int) list
