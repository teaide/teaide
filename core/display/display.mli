(** The display channel (docs/os.md §4.4): the latest frame of every surface, and for each attached compositor a lane per
    surface with at most one frame it has not acknowledged. Frames are derived from the processes, so nothing here is
    journaled. A surface is a widget, by its id. *)

(** One compositor's lane for one surface: whether it shows the surface, what it painted, and the frame on its way. *)
module Lane : sig
  type 'tree t

  (** A frame to send: the edits from [base] (0 when the compositor holds nothing usable, then [from] is [None]) to
      [version]. *)
  type 'tree frame = { base : int; from : 'tree option; version : int; tree : 'tree }

  (** Hidden, holding nothing, nothing on its way. *)
  val empty : 'tree t

  (** The compositor attached saying it holds [version]; [tree] is that version as the kernel still knows it, or [None]
      when it no longer does, and the next frame is then a full one. *)
  val held : version:int -> 'tree option -> 'tree t -> 'tree t

  val seen : Protocol.visibility -> 'tree t -> 'tree t

  (** The compositor painted [version]: the frame on its way lands when it is that version; any other version is stale
      and changes nothing. *)
  val acked : int -> 'tree t -> 'tree t

  (** What to send now, given the latest frame of the surface: the diff to the latest when the surface is shown,
      nothing is on its way and the compositor does not hold the latest already. *)
  val next : latest:(int * 'tree) option -> 'tree t -> 'tree t * 'tree frame option

  val sight : 'tree t -> Protocol.visibility

  (** The version the compositor holds, 0 for none. *)
  val painted : 'tree t -> int

  (** The version on its way, if any. *)
  val flying : 'tree t -> int option
end

(** The kernel's side of the channel: every surface's latest frame and the compositors attached to it. *)
type t

(** One attached compositor: one per socket. *)
type session

val create : unit -> t

(** A surface drew a new tree: it becomes the surface's latest frame and goes to every compositor that shows the
    surface and has nothing of it on the way. A tree equal to the latest changes nothing. *)
val publish : t -> Protocol.widget_id -> Yojson.Safe.t -> unit

(** [Shown] when some attached compositor shows the surface. *)
val shown : t -> Protocol.widget_id -> Protocol.visibility

(** Resolves the next time a compositor shows a surface it did not show before. *)
val sighted : t -> unit Lwt.t

(** The surfaces some compositor shows. *)
val showing : t -> Protocol.widget_id list

val attach : t -> send:(Protocol.reply -> unit Lwt.t) -> session

(** [display.attach]: the versions the compositor still holds from earlier connections. *)
val held : session -> Protocol.held list -> unit

(** [display.acks]: the versions the compositor painted. *)
val acked : session -> Protocol.painted list -> unit

(** [surface.visibility]. *)
val seen : session -> Protocol.widget_id -> Protocol.visibility -> unit

(** The socket closed: the compositor shows nothing any more. *)
val detach : session -> unit
