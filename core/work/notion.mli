(** One-way import of a Notion export ("Markdown & CSV": a page is [<Title> <32 hex id>.md], its subpages in a folder
    beside it) into docs. Ids and links are kept: each page becomes one doc whose front matter names its Notion id and
    address, at a path derived from its title alone, and every link to an exported page (a relative [.md] path or a
    notion.so address) is rewritten to that page's doc; links to pages outside the export are left as they are. The
    same export imports to the same docs, whatever the order of its files. *)

type error = No_pages  (** No file of the export is a page. *)

type page = private { id : string; title : string; path : string; markdown : string }

val import : (string * string) list -> (page list, [> `Notion of error ]) result
val id_of : string -> string option
