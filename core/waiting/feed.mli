(** What waits for the person from every source: each key once, newest first, times as RFC 3339 text. *)

type t = private Protocol.waiting_item list

val ordered : Protocol.waiting_item list -> t
val gathered : kept:t -> (Protocol.waiting_source * Protocol.waiting_item list option) list -> t

(** An item put off until a time. *)
type later = { key : string; until : string }

val shown : following:Protocol.waiting_source list -> muted:Protocol.waiting_kind list -> later:later list -> now:string -> t -> t
val arrived : before:t -> answered:Protocol.waiting_source list -> t -> Protocol.waiting_item list

val counts : t -> (Protocol.waiting_source * int) list
