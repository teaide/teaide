(** The daemon's state folder, [$TEAIDE_HOME] or [~/.teaide], and its sockets' folder; both private (0700). *)

type t = private { root : string; run : string }

val resolve : unit -> t
val at : string -> t
val socket : t -> string
val registry : t -> string
val cores : t -> string
val hosts : t -> string
val logs : t -> string
val bundles : t -> string

(** The folder the launcher's core runs in, when TeaIDE starts with no project: private, and with no integrations to start. *)
val launcher : t -> string
