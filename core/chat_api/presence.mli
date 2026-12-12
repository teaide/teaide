(** Whether the person is in a chat now, and their time in chats. *)
type t

val away : t

val entered : t -> Protocol.session_ref option -> at:float -> t

val chat : t -> Protocol.session_ref option

val minutes : t -> at:float -> minute:float -> int
