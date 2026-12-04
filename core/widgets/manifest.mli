(** What a widget's or a layer's program may call (docs/os.md §6.2, OS-5), enforced as teagent's ceiling (R-T141), so a
    call outside it is refused before any layer or consent card sees it. A plain widget's is what its imports need:
    the calls of each device module its sources import, and every feed. An app's is what its imports need and its
    [app.json] grants, both (docs/apps.md). *)

type t

(** Whether the person granted an app the rights its [app.json] asks for, or everything but reading is withheld. *)
type standing = Granted | Withheld

(** A module an app imports and its [app.json] grants nothing of, with the right that would. *)
type missing = { imported : string; right : string }

val declared : Device.t list -> string list -> t
val within : Apps.App.rights -> standing -> Device.t list -> string list -> (t, [> `Manifest of missing ]) result
val ceiled : t -> Device.t list -> 'state Handler.t -> 'state Handler.t

(** The hosts [fetch] may reach: app.json's [rights.network] when the app imports [Fetch] and holds its rights, else none. *)
val hosts : t -> string list
