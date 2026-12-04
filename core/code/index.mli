(** The index of a project's files ([Files]): each file's hash (of its extension and text), its outline read
    lexically, the symbols a language server gave for that text, and the words it uses. A refresh reads again only the
    files whose size, time or content changed; what a text gives is kept by its hash, so the same text in another
    worktree or back after an undo is not read again. Kept on disk in [ROOT/.teaide/index/]: [tree.json] lists every
    file with its hash and the root hash over them, and [objects/] holds what each hash gives. Bounded: the first
    20 000 files by path, and a file over 1 MB is listed with nothing read from it; past 20 000 the rest are not in the
    index (nor the map, nor symbol queries), while [Search] still reads them. *)

type t

(** Symbols a language server gave for a file's text, and the server's name. *)
type served = { server : string; symbols : Symbol.t list }

(** A file: its outline (none for a language the map does not read, or over 1 MB) and its symbols once a server gave them. *)
type entry = { path : string; outline : Outline.t option; served : served option }

(** Where a definition was read from: the file's outline, or a language server by its name. *)
type source = Lexical | Server of string

(** Where a name is defined: its file and line, its kind, the server's detail or the outline's signature, where that
    came from, and how many times the project's files use the name besides its definitions. *)
type definition = { path : string; line : int; kind : string; detail : string; source : source; references : int }

(** Why the index was not written to disk: the system's report. *)
type error = Unwritable of string

val built : string -> t
val refreshed : t -> t

(** The index of another folder, as [built] there, reading again only the files whose text this index has not seen. *)
val grafted : t -> onto:string -> t

(** The index kept in the folder's [.teaide/index/], refreshed; built afresh when there is none or it is unreadable. *)
val loaded : string -> t

(** Writes the index to the folder's [.teaide/index/]: the objects it lacks, then the tree, then drops the objects no
    file names any more. *)
val saved : t -> (unit, [> `Index of error ]) result

val root : t -> string

(** The root hash: over every file's path and hash, in path order. *)
val hash : t -> string

(** Sorted by path. *)
val entries : t -> entry list

(** Files in a language a server may read and not yet given symbols, each with its hash, by path. *)
val unserved : t -> (string * string) list

(** The symbols a server gave for a file whose hash was this one; nothing changes when the file has another hash now. *)
val served : t -> hash:string -> Symbol.file -> t

(** Where the name is defined, the last part of a dotted name ([Index.built] is [built], files of [Index] first):
    the definitions that match it with its case, else without; implementations before interfaces, then by path and line. *)
val definitions : t -> string -> definition list

(** How many times the project's files use the name, besides the files that define it. *)
val references : t -> string -> int

(** Files by how much their symbols have to do with the text: 3 for a file that defines it, 2 for one whose symbols
    have it in their name, 1 for one that uses it as a word. Files with none are left out. *)
val relevance : t -> string -> (string * int) list
