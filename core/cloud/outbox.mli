(** What a link has yet to send: its own messages first, then one frame from each waiting stream in turn, so one
    stream's large answer never holds another stream's handshake back. A stream's frames and its close keep their order. *)

type t

(** Whether a message was queued, or its stream already has as many frames waiting as one stream may. *)
type push = Queued | Full

(** How many frames one stream may have waiting. *)
val per_stream : int

val create : unit -> t
val push : t -> Cloud_wire.Link.Up.t -> push

(** The next batch, at most about [bytes] of frame data unless one frame alone is more; empty when nothing waits. *)
val take : t -> bytes:int -> Cloud_wire.Link.Up.t list

val clear : t -> unit
