(** Whether the person is in a chat now, and how long they have been in chats since the core started. *)
type t

val away : t

(** The person opened a chat, or left the chats ([None]). *)
val entered : t -> Protocol.session_ref option -> at:float -> t

val chat : t -> Protocol.session_ref option

(** Whole minutes in chats, a minute being [minute] seconds of the core's clock. *)
val minutes : t -> at:float -> minute:float -> int
