(** One-way import of a Jira export (the JSON of Jira Cloud's issue search, [{"issues": [...]}]) into native issues
    and a board. Ids and links are kept: each issue becomes one native issue that remembers its key ([origin]), whose
    id is derived from the site and the key, so importing the same export twice, or two overlapping exports, adds
    nothing twice; a link between two exported issues becomes one native link, a link to an issue outside the export
    keeps pointing at Jira. *)

type error = Not_an_export of string  (** Why the JSON is not an issue search result. *)

type imported = {
  events : Event.t list;
  issues : int;
  links : int;  (** Native links between exported issues. *)
  skipped : string list;  (** Issues without a key or a summary, as JSON. *)
}

val import : Yojson.Safe.t -> (imported, [> `Jira of error ]) result
val subject : site:string -> string -> Chat.Ulid.t
