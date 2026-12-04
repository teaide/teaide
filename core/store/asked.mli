(** Words about the IDE Store, read with no model (docs/store.md, "Words"): "open the store", "открой магазин", "find a
    game in the store", "найди игру в сторе", "install snake", "установи snake", "update my apps", "обнови
    приложения", "show snake in the store". "install X" is read only when a store lists X or the words name the
    store, so "install the dependencies" stays a goal. *)

type t =
  | Open_store
  | Search of { words : string; kind : Apps.App.Kind.t option }
  | Show of string  (** An app's page. *)
  | Install of string
  | Update_all

(** [listed] are the names of the apps the stores list. *)
val read : listed:string list -> string -> t option

(** The Store screen's view the words open. *)
val view : t -> Protocol.store_view
