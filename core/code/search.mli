(** Names and text searched across a project's files as git sees them ([Files]): never in a file [.gitignore]
    ignores, nor under [.git/] or [.teaide/]; with the changes a session staged and has not written read in place of
    the files on disk. At most 20 lines a file. *)

(** What is searched: a name, matched as a whole word and with its case, or other text, matched with its case only
    when it has a capital. *)
type query = private Name of string | Words of string

val query : Derived.Words.t -> query

(** What a matched line is to the search: the top-level definition of the name ([Outline]), another line that has
    it, or text when the query is not a name. *)
type kind = Definition | Use | Text

type hit = { path : string; line : int; snippet : string; kind : kind }

(** A file a session changed and has not written yet: its text now, or deleted. *)
type staged = Written of { path : string; text : string } | Deleted of string

(** How the files are read: ripgrep, run as this program, or the core's own scan. *)
type engine = Ripgrep of string | Scan

(** Ripgrep when [rg] runs, the scan otherwise. *)
val engine : unit -> engine

(** The hits, definitions first, then by how much their file's symbols have to do with the query ([Index.relevance]),
    then by path and line, at most the limit; and how many more there were. *)
type t = { hits : hit list; more : int }

(** Searches the index's folder; a line is a definition when the index or the file's outline says so. *)
val run : engine -> index:Index.t -> staged:staged list -> glob:Assist.Glob.t option -> limit:int -> query -> t
val to_json : t -> Yojson.Basic.t
val t_jsonschema : Yojson.Basic.t
