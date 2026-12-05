(** The self map as the directory of the [ui] server (docs/kernel.md §3, docs/self.md step 5). A [ui] handle reads it:
    [list] the entries, of one kind or all; [resolve] words to one entry, two to four, or none, with no model; [entry]
    one ref. Each entry answers as [Catalogue.json] does: ref, kind, title, names, about, can and where. An agent's
    handle reads the map its process may see ([Catalogue.for_agents]). [opened] reads what an [open] asks for: the
    thing, and whether for the person or for everyone. Errors are coded JSON. [served] answers the map as the files of
    the root [/ui] (R-T183): a folder per kind ([/ui/file], [/ui/budget]), a file per entry by its id, holding the
    entry's JSON; read-only, so a write, a removal or a commit is refused. *)

(** Which read a [ui] handle asks for. *)
type read = List | Resolve | Entry

val read_of_tool : string -> read option
val answered : Catalogue.t -> read -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result
val opened : Catalogue.t -> Yojson.Safe.t -> (Catalogue.entry * Summoning.reach, Yojson.Safe.t) result
val served : Catalogue.t -> Scheme.request -> Scheme.response
