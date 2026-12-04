(** An OCaml release by its major, minor and patch numbers; a suffix ([+ox], [~beta1]) is dropped. *)

type t

val of_string : string -> t option
val to_string : t -> string
val compare : t -> t -> int
