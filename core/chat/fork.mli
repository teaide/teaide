(** A new conversation that starts where another stood at one of its turns: a [Forked] event naming the source and
    the turn, a title, then a copy of every turn up to that one, each quoting the turn it copies, and, when that turn
    was answered in a runtime's own session, a binding that makes the fork's first turn fork that session natively.
    The source is not touched. *)

(** A fresh event id and the stamp it gets, in the order they are asked for. *)
type mint = unit -> Ulid.t * Stamp.t

type refusal = No_such_turn of Ulid.t

val events : source:Conversation.t -> through:Ulid.t -> author:Author.t -> mint -> (Ulid.t * Event.t list, [> `Fork of refusal ]) result
