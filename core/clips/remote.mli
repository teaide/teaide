(** A sound, a picture or a video on the network, at a host the person let a widget reach. *)

type t

val granted : hosts:string list -> string -> (t, [> `Not_granted of string | `Unreachable of string ]) result
val url : t -> string

(** Where the shell loads it: [media/<widget>/<signature>/<the URL, base64url>], for that widget alone, with no query a guest's veil reads as a secret. *)
val address : Protocol.widget_id -> t -> string

(** What a path the core signed, [/media/<widget>/<signature>/…], stands for. *)
val opened : path:string -> (t, [> `Forbidden ]) result
