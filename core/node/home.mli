(** The daemon's state folder, [$TEAIDE_HOME] or [~/.teaide], and its sockets' folder; both private (0700). The
    launcher runs in its [launcher] folder, which is also General's: the project of chats that need none. *)

type t = private { root : string; run : string }

val resolve : unit -> t
val at : string -> t
val socket : t -> string
val registry : t -> string
val cores : t -> string
val hosts : t -> string
val logs : t -> string
val bundles : t -> string

val launcher : t -> string
val general : t -> string
val readied : t -> string -> string option
