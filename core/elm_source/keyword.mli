(** A word Elm or Dartea keeps for its syntax, which no name may be. *)
type t = If | Then | Else | Case | Of | Let | In | Type | Alias | Module | Where | Import | Exposing | As | Port | Infix | Effect
[@@deriving enumerate, eq, show]

val to_string : t -> string
