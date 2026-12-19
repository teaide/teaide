(** What a lambda's argument, a function's argument or a branch of a [case] matches. *)
type t = Variable of Lower.t | Anything | Constructor of { qualifier : Module_name.t option; name : Upper.t; arguments : t list }
[@@deriving eq, show]
