(** What a widget's or a layer's program may call (docs/os.md §6.2, OS-5), enforced as teagent's ceiling (R-T141), so a
    call outside it is refused before any layer or consent card sees it. A plain widget's is what its imports need:
    the calls of each device module its sources import, and every feed. An app's is what its imports need and its
    [app.json] grants, both (docs/apps.md). *)

type t

(** Whether the person granted an app the rights its [app.json] asks for, or everything but reading is withheld. *)
type standing = Granted | Withheld

(** Whether the person let a widget's app into their chats; never by default. *)
type chat = Not_in_chats | In_chats of { section : Apps.App.Chat.t; bar : Chat_api.Bar.t }

(** A module an app imports and its [app.json] grants nothing of, with the right that would. *)
type missing = { imported : string; right : string }

val declared : Device.t list -> string list -> t
val within : Apps.App.rights -> standing -> Device.t list -> string list -> (t, [> `Manifest of missing ]) result

val into_chats : chat -> t -> t

val chat : t -> chat

(** What app.json's people section lets the widget do, narrowed to seeing while the person has not allowed the app;
    nothing for a widget without an app.json. *)
val people : t -> Apps.App.people

(** The same for the devices section. *)
val devices : t -> Apps.App.devices

(** The same for the account section. *)
val account : t -> Apps.App.account

(** Whether a widget may follow TeaIDE's feeds (Bus); the chats' own feed is apart. *)
type feeds = Follows_feeds | No_feeds

val feeds : t -> feeds

(** Whether a widget may record and play sound with the [Audio] module. *)
type audio = Records | No_audio

val audio : t -> audio

val requesting_host : t -> string -> (Capability.Network.Host.t * t) option

val ceiled : t -> Device.t list -> 'state Handler.t -> 'state Handler.t

(** The hosts [fetch] may reach: app.json's [rights.network] when the app imports [Fetch] and holds its rights, else none. *)
val hosts : t -> string list
