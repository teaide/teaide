(** Questions asked before conversations existed ([question.asked] without a conversation, then answered or failed)
    as conversations of one turn and its answer. Ids are derived from the checkout's id and the question's, so
    migrating the same log again yields the same events and adds nothing. *)

val events : replica:Ulid.t -> asker:Author.t -> Protocol.event list -> Event.t list
