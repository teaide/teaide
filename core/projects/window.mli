(** Every project's chats for one window: this core's own rows, the other projects' listings and the places journal. *)

(** A project with the chats its core listed. *)
type listed = Protocol.chat_project * Protocol.chat_row list

(** A project's rows without the chats the person deleted. *)
val present : Places.t -> Protocol.chat_project -> Protocol.chat_row list -> Protocol.chat_row list

val merged : this:Protocol.chat_project -> own:Protocol.chat_row list -> listed list -> known:Protocol.chat_project list -> Places.t -> Protocol.chat_row list
val projects : listed list -> Protocol.chat_project list -> Protocol.chat_project list
