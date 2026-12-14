(** The shape of a tool's answer, read from the JSON Schema it declares (MCP's [outputSchema]): what a widget can
    decode into Elm types, and [Any] for the rest. *)
type t =
  | Text
  | Whole
  | Fraction
  | Truth
  | Many of t
  | Fields of field list  (** An object of these members, at least one, each key once. *)
  | Nullable of t  (** The value or [null]; never of another [Nullable]. *)
  | Any  (** Any JSON, kept as it came. *)

(** A member of an object, and whether every answer has it. *)
and field = { key : string; need : need; shape : t }

and need = Required | Optional

val of_json : Yojson.Safe.t -> t

val bare : Yojson.Safe.t -> Yojson.Safe.t
(** The schema of one property without the [null] beside it: what is given when it is given. *)
