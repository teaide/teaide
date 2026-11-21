(** Where one machine's daemon keeps its state: [$TEAIDE_HOME], else [~/.teaide]. Sockets live in [run/] under it, or,
    when that path is too long for a Unix socket, in a short folder of [/tmp] named after it. Both are private to the
    person (0700). *)

type t = private { root : string; run : string }

val resolve : unit -> t
val at : string -> t
val socket : t -> string
val registry : t -> string
val cores : t -> string
val hosts : t -> string
val logs : t -> string
val bundles : t -> string
