(** Every conversation event a checkout knows: a grow-only set keyed by event id. Merging two ledgers is their union,
    so it is commutative, associative and idempotent, and every replica that saw the same events shows the same
    conversations. *)

type t

val empty : t
val add : Event.t -> t -> t
val union : t -> t -> t
val unknown : t -> Event.t list -> Event.t list
val events : t -> Event.t list
val of_conversation : t -> Ulid.t -> Event.t list
val conversation : t -> Ulid.t -> Conversation.t option
val conversations : t -> Conversation.t list
val clock : t -> Stamp.t
val size : t -> int
