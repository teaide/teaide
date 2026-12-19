(** An Elm module, printed in the layout elm-format gives. *)
type t = { name : Module_name.t; exposing : Exposing.t; doc : string option; imports : Import.t list; declarations : Declaration.t list }
[@@deriving eq, show]

val print : t -> string
