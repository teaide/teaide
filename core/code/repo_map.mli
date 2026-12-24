(** A map of the project for a model's brief: its files ranked by how near they are to the goal, each with its module
    and top-level definitions, cut to a token budget. An OCaml file with an interface is one entry, shown by the
    interface's definitions. A file a language server read shows its top-level symbols, most used first, with the
    outline's signature or the server's detail; another shows its outline's definitions in order. The first line says
    which: "symbols from ocamllsp", "lexical", or both. The same index draws the same bytes. *)

(** The map's text, how many files it shows and how many the project has. *)
type t = private { text : string; shown : int; files : int }

(** The files best first: a file the goal names by its path, then one it names by its file name, then by the goal's
    words in its name, folders, module and definitions, how lately and how often commits changed it and how shallow it
    is; then the first 40 again with how often the project uses their most used definition ([Uses]). An implementation comes right before its interface. *)
val ranked : Engine.t -> Index.t -> History.t -> goal:string -> string list

(** As many of the ranked files and their definitions as fit in [budget] tokens; an empty text when not even its first
    line fits. *)
val drawn : Engine.t -> Index.t -> History.t -> goal:string -> budget:int -> t

(** Tokens a text costs as the core estimates them: four bytes to a token. *)
val tokens : string -> int
