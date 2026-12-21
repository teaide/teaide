(** A widget's own modules as the optimised build takes them: with no use of [Debug], which [elm make --optimize]
    refuses and the interpreter does not run. *)

type t

(** A use of [Debug] in a widget's module: the module, what it named ([Debug.toString], or [Debug] in an import),
    and where. *)
type use = { module_name : string; named : string; line : int; column : int }

(** The modules, or every use of [Debug] in them. *)
val of_modules : (string * string) list -> (t, use * use list) result

val modules : t -> (string * string) list

(** What the build says of the uses, as the Elm compiler reports a problem: a header, a line, each use under its line. *)
val report : (string * string) list -> use * use list -> string
