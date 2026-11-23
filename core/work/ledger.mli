(** Every work event a workspace knows: a grow-only set keyed by event id. Merging two ledgers is their union, so it is
    commutative, associative and idempotent, and every replica that saw the same events shows the same objects. *)

type t

val empty : t
val add : Event.t -> t -> t
val union : t -> t -> t
val unknown : t -> Event.t list -> Event.t list
val events : t -> Event.t list
val of_subject : t -> Chat.Ulid.t -> Event.t list
val issues : t -> Issue.t list
val boards : t -> Board.t list
val clock : t -> Chat.Stamp.t
val size : t -> int
