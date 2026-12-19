(** An Elm type, as an annotation or an alias writes it. *)
type t =
  | Variable of Lower.t  (** [msg] *)
  | Named of { qualifier : Module_name.t option; name : Upper.t; arguments : t list }  (** [Decode.Decoder a] *)
  | Function of t * t  (** [a -> b]; a chain nests to the right. *)
  | Record of (Lower.t * t) list
  | Unit
[@@deriving eq, show]
