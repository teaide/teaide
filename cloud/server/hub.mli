(** Who is on [/link], the streams between them, and what to send where. Pure: the server carries out its actions.
    A stream joins two links of one account; its frames pass through unread. *)

type t

(** One open [/link] socket, numbered by the hub. *)
type link = private int

(** What the server should do. *)
type action = Send of { link : link; message : Cloud_wire.Link.Down.t } | Drop of link  (** Close the socket. *)

val empty : Limit.budget -> t
val join : t -> Member.t -> t * link * action list
val hear : t -> now:float -> link -> Cloud_wire.Link.Up.t -> t * action list
val leave : t -> link -> t * action list
val revoked : t -> Cloud_wire.Device.Id.t -> t * action list
val streams : t -> int
