(** The kinds of app [teaide new app] starts from an example (examples/apps), each the example of its kind. *)

type t = View | Canvas | Server | Filesystem | Game

val all : t list
val of_string : string -> t option
val to_string : t -> string
val kind : t -> App.Kind.t
