(** A search index over conversations, built in memory from the ledger whenever it grows; deleting it loses nothing.
    A conversation matches when every word of the query starts some word of its title or turns; a match in the
    title weighs more, then the newest wins. *)

type t

val build : Conversation.t list -> t
val search : t -> string -> Ulid.t list
