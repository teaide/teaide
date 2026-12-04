(** Which public keys speak for which author: the person's own key once they make it, the keys listed by the stores
    the person's settings trust, and the keys the person bound by hand, in [<config>/apps/authors.json]
    ([{ "<handle>": [ "ed25519:…" ] }]). *)

type t

val empty : t
val bound : t -> handle:string -> Key.Public.t -> t
val keys : t -> string -> Key.Public.t list
val union : t -> t -> t

type error = Unreadable of { path : string; report : string }

val read : config:string -> (t, [> `Authors of error ]) result
val write : config:string -> t -> (unit, [> `Authors of error ]) result
val explained : error -> string
