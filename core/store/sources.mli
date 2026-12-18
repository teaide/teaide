(** The stores TeaIDE reads (docs/store.md, "Sources"): each a name, where its [index.json] is, and the key its index
    must be signed with. The person lists theirs under [store.sources] in [<config>/workspace/settings.json], the
    organization under the same key in [<config>/org/settings.json]; when the organization's [policy.json] locks
    [store.sources], only its stores are read and every other one is blocked. *)

(** Where a store is: the built-in catalog, a local folder or an https address. *)
type place = Bundled | Folder of string | Url of string

type t = { name : string; at : place; key : Key.Public.t }

(** Which stores are read: the organization's and the person's, or only those the organization pinned. *)
type policy = Open of t list | Pinned of t list

type error = Unreadable of { path : string; report : string } | Misshaped of { path : string; source : string } | Unfetched of string

val read : config:string -> (policy, [> `Sources of error ]) result
val listed : policy -> t list

(** Reads a store's index and checks it against the source's key. *)
val index : t -> (Index.t, [> `Sources of error | `Index of Index.error ]) result Lwt.t

(** A file of a store: a path under it (as its index names packages and screenshots), or a full address. *)
val fetched : t -> string -> (string, [> `Sources of error ]) result Lwt.t

(** Bytes from a file on this machine or an https address. *)
val got : string -> (string, [> `Sources of error ]) result Lwt.t

val explained : error -> string
