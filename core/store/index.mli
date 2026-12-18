(** A store's catalog, [index.json] (docs/store.md, "The catalog"): one entry per app with its releases, a hash chain
    over the entries and their releases like the evidence pack's, and the store's ed25519 signature over the chain's
    head. Only an index in its printed form, whose chain recomputes and whose signature is the trusted key's, reads. *)

(** Where the Store files an app, one place each, as its author says in [store.json]; an app that does not say is
    a game when its kinds hold [game], else a utility. *)
module Category : sig
  type t = Developer_tools | Browser | Docs | Productivity | Games | Utilities

  val all : t list
  val of_string : string -> t option
  val to_string : t -> string
end

(** One version of an app: its content hash, where its package is (a path under the store, or a URL), its size. *)
type release = private { version : Apps.App.Version.t; hash : Package.Hash.t; file : string; size : int }

type entry = private {
  name : Apps.App.Name.t;
  title : string;
  summary : string;
  author : string;
  key : Key.Public.t;
  kinds : Apps.App.Kind.t * Apps.App.Kind.t list;
  category : Category.t;
  rights : string list;  (** As the consent card shows them. *)
  tags : string list;
  licence : string;
  icon : string option;  (** A path under the store. *)
  screenshots : string list;  (** Paths under the store. *)
  page : Page.t option;  (** What its author says to sell it. *)
  releases : release * release list;  (** The newest first. *)
  chain : string;
}

type t = private { store : string; key : Key.Public.t; entries : entry list; head : string; signature : Key.Signature.t }

(** What an app's author says about it in the store, from [store.json] beside [app.json]. *)
type listing = private {
  summary : string;
  category : Category.t;
  tags : string list;
  licence : string;
  icon : string option;  (** A file of the package. *)
  screenshots : string list;
  page : Page.t option;
}

type error =
  | Not_json of string
  | Misshaped of string
  | Not_canonical
  | Chain_broken of string  (** The entry whose chain does not recompute, or [head]. *)
  | Another_key  (** Signed by a key other than the one trusted for this store. *)
  | Forged
  | Unlisted of string  (** The package has no usable [store.json], and why. *)
  | Not_newer of { listed : string; given : string }

val listing : Package.t -> (listing, [> `Index of error ]) result
val read : trusted:Key.Public.t -> string -> (t, [> `Index of error ]) result
val print : t -> string

(** The index with this package's release added (its entry made or brought up to date from the package), the
    chain recomputed and signed again by [secret]; a fresh index when there is none yet. *)
val published :
  Key.Secret.t ->
  store:string ->
  t option ->
  Package.t ->
  file:string ->
  icon:string option ->
  screenshots:string list ->
  (t, [> `Index of error ]) result

val find : t -> Apps.App.Name.t -> entry option
val latest : entry -> release

(** Each entry's author bound to the key it lists. *)
val authors : t -> Authors.t

val explained : error -> string
