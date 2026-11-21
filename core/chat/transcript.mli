(** A conversation as a Markdown document: its title, then each turn under who wrote it, answers with their sources. *)

val markdown : Conversation.t -> string
