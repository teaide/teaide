(** Every store the person's settings list, read and checked (docs/store.md, "The catalog"): their entries, the
    authors they vouch for, and the ones that could not be read, with why. *)

type listed = { source : Sources.t; index : Index.t }

type t = private { policy : Sources.policy; listed : listed list; unread : (string * string) list  (** A store's name and why. *) }

val read : config:string -> (t, [> `Sources of Sources.error ]) result Lwt.t

(** The keys of [<config>/apps/authors.json], with store authors. The example key only applies to bundled hashes. *)
val authors : ?listed:Package.Hash.t -> config:string -> t -> Authors.t

(** The store that lists an app first, and its entry; [store/name] names the store. *)
val entry : t -> string -> (Sources.t * Index.entry) option

(** Entries whose name, title, summary or tags hold every word, of the kind when one is given, by store order. *)
val search : t -> words:string -> kind:Apps.App.Kind.t option -> (Sources.t * Index.entry) list

(** The newest release's package of an entry, as its store holds it. *)
val package : Sources.t -> Index.entry -> (Package.t, [> `Sources of Sources.error | `Package of Package.error ]) result Lwt.t
