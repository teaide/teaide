(** The core-hosted [store] integration (docs/store.md, "The Store screen"): the Store screen and agents search the
    stores, read an app's page and the installed apps through it. An install, or an update whose rights grow, is
    only proposed: it waits on the person's consent card ([app_install]) and is done, and journaled, when they allow
    it. Removing asks as any changing call does when an agent calls it. *)

type t

val create : Log.t -> session:Protocol.session_id -> config:string -> changed:(unit -> unit) -> t
(** What [store.remove] takes: an installed app, and what becomes of its data. *)
type removed = { name : Derived.Words.t; data : Installed.data }

val removed_of_json : Yojson.Basic.t -> removed
val removed_to_json : removed -> Yojson.Basic.t
val host : t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result

(** What the person's words came to: a proposal on its card, updates done or asked, or why not. *)
val install : t -> string -> (string, string) result Lwt.t

val update_all : t -> string Lwt.t

(** The entries of the stores as last read, at once; a read older than a few seconds starts another. *)
val cached : t -> Index.entry list

(** The names of the apps the stores list, for reading words. *)
val listed : t -> string list Lwt.t
