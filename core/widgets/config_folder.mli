(** A person's TeaIDE folder with the identity stored once in it, in [<folder>/config-id], so the journal a project
    shares can tell one config folder's personal events from another's (D99). The identity never changes once
    written; a folder that cannot be written gets one from its real path, the same on every start. *)

type t

val opened : string -> t

val folder : t -> string
val id : t -> string
