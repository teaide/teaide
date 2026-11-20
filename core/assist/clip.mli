(** Texts cut to the room a prompt has left, on a UTF-8 boundary. *)

val cut : room:int -> string -> string * Protocol.fit
