(** The self map as the directory of the [ui] server (docs/kernel.md §3, docs/self.md step 5). A [ui] handle reads it:
    [list] the entries, of one kind or all; [resolve] words to one entry, two to four, or none, with no model; [entry]
    one ref. Each entry answers as [Catalogue.json] does: ref, kind, title, names, about, can and where. An agent's
    handle reads the map its process may see ([Catalogue.for_agents]). [opened] reads what an [open] asks for: the
    thing, and whether for the person or for everyone. Errors are coded JSON. [served] answers the map as the files of
    the root [/ui] (R-T183): a folder per kind ([/ui/file], [/ui/budget]), a file per entry by its id, holding the
    entry's JSON; read-only, so a write, a removal or a commit is refused. *)

(** A kind of ref, by its word. *)
module Kind : sig
  type t = One of Ref.kind
end

type listing = { kind : Kind.t option }
type resolving = { words : Derived.Words.t }
type naming = { ref : Derived.Words.t }

(** Which read a [ui] handle asks for. *)
type read = List of listing | Resolve of resolving | Entry of naming

(** What an [open] asks for, as it came. *)
type opening

(** A call of a [ui] handle. *)
type call = Read of read | Open of opening

val offers : call Integration.Offer.t list
val answered : Catalogue.t -> read -> (Yojson.Safe.t, Yojson.Safe.t) result

(** The same for a call through the hub, where nothing opens: [open] is an agent's, behind the consent card. *)
val hosted : Catalogue.t -> call -> (Yojson.Safe.t, Yojson.Safe.t) result

val opened : Catalogue.t -> opening -> (Catalogue.entry * Summoning.reach, Yojson.Safe.t) result
val served : Catalogue.t -> Scheme.request -> Scheme.response
