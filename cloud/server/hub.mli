(** Who is on [/link], the streams between them, and what to send where. Pure: the server carries out its actions.
    A stream joins two links of one account, or a guest to the core whose live door its key opens; its frames pass
    through unread. *)

type t

(** One open [/link] socket, numbered by the hub. *)
type link = private int

(** Who holds a link: a device of an account, or a guest through a door of a device's core, which spends a bucket of its own. *)
type party = Device of Member.t | Guest of { host : Member.t; visit : Cloud_wire.Door.visit; expires : float }

(** What the server should do. *)
type action = Send of { link : link; message : Cloud_wire.Link.Down.t } | Drop of link  (** Close the socket. *)

val empty : Limit.budget -> t
val join : t -> Member.t -> t * link * action list

(** A guest's link, while the core it visits serves a live door its key opens; it sees no presence and serves nothing. *)
val visit : t -> now:float -> Cloud_wire.Door.visit -> (t * link * party) option

val hear : t -> now:float -> link -> Cloud_wire.Link.Up.t -> t * action list
val leave : t -> link -> t * action list

(** A device left the account: its links close, and its guests' with them. *)
val revoked : t -> Cloud_wire.Device.Id.t -> t * action list

val streams : t -> int
