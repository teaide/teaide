(** The earlier turns of a conversation as a follow-up's read-only session gets them: each turn cut to
    [Assist.Context.item_cap], all of them to [Assist.Context.total_cap], the newest kept first. *)

(** A turn as the session is told it, and how much of its text fit. *)
type recalled = { turn : Conversation.turn; text : string; fit : Protocol.fit }

val kept : item:int -> total:int -> Conversation.turn list -> recalled list
val prompt : Conversation.t -> string
