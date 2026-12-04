(** The messages an Elm program accepts, read from its source: the constructors of its [Msg] type, with the types of
    what each carries ("Tick Float", "Reset"), none when the module declares no [Msg] type. *)

val of_source : string -> string list
