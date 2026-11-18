(** A tool's arguments as a form asks for them, read once from its JSON Schema. *)

(** How a person gives one argument. *)
type kind =
  | Text
  | Number
  | Toggle
  | Choice of string list  (** One of these, from the schema's [enum]. *)
  | Strings  (** An array of strings. *)
  | Json  (** Any other shape, written as JSON. *)

(** Whether the tool runs without the argument. *)
type need = Required | Optional

type t = { name : string; kind : kind; need : need; default : Yojson.Safe.t option; about : string }

val of_schema : Yojson.Safe.t -> t list
val json : t -> Yojson.Safe.t
