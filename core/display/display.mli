(** The display channel (docs/os.md §4.4): each surface's latest frames, at most one unacknowledged per compositor. *)

(** One compositor's lane for one surface: shown or hidden, the version painted, the frame on its way. *)
module Lane : sig
  type 'tree t

  (** A frame to send: the edits from [base], 0 for a full tree, to [version]. *)
  type 'tree frame = { base : int; from : 'tree option; version : int; tree : 'tree }

  val empty : 'tree t
  val held : version:int -> 'tree option -> 'tree t -> 'tree t
  val seen : Protocol.visibility -> 'tree t -> 'tree t
  val acked : int -> 'tree t -> 'tree t
  val next : latest:(int * 'tree) option -> 'tree t -> 'tree t * 'tree frame option
  val sight : 'tree t -> Protocol.visibility
  val painted : 'tree t -> int
  val flying : 'tree t -> int option
end

(** Every surface's latest frames and the compositors attached. *)
type t

(** Whether a surface's frames reach a compositor: sent, or withheld from it (the owner's own sheets from a guest). *)
type reach = Sent | Withheld

(** One attached compositor, one per socket. *)
type session

val create : unit -> t

(** Gives the version the tree goes out as: a new one, or the latest frame's when the tree is the same. *)
val publish : t -> Protocol.widget_id -> Yojson.Safe.t -> int
val behind : t -> Protocol.widget_id -> unit
val shown : t -> Protocol.widget_id -> Protocol.visibility
val sighted : t -> unit Lwt.t

(** Whether any compositor draws surfaces; one that only listens, as the daemon does, is not counted. *)
type presence = Attended | Unattended

val presence : t -> presence

(** [alias] names the surface a compositor's request stands for (another person's own desktop for the starter's
    workspace program); frames go back under the name the compositor asked for. [reaches] withholds a surface's frames
    from this compositor whatever it asks for (by default every surface is sent). *)
val attach : t -> ?alias:(string -> string) -> ?reaches:(Protocol.widget_id -> reach) -> send:(Protocol.reply -> unit Lwt.t) -> unit -> session

val held : session -> Protocol.held list -> unit
val acked : session -> Protocol.painted list -> unit
val seen : session -> Protocol.widget_id -> Protocol.visibility -> unit
val detach : session -> unit
