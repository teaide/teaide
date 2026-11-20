(** Path patterns as rule files write them: [**] spans folders, [*] and [?] stay inside one, [{a,b}] picks one
    of its parts, and a pattern without a slash matches the file name in any folder. *)

type t

(** Why a pattern was refused. *)
type error = Empty | Unclosed of string  (** A [{] without its [}]. *)

val parse : string -> (t, [> `Glob of error ]) result
val text : t -> string
val test : t -> string -> [ `Match | `Miss ]
