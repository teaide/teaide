(** Who wrote an event of a conversation. A person's [key] is their checkout's id and their person id there, so
    authors from two machines never collide; [name] and [colour] travel with every event. *)

type t = private
  | Person of { key : string; name : string; colour : string }
  | Assistant of { model : string }  (** The read-only session that answers, and the model behind it. *)

val person : key:string -> name:string -> colour:string -> t
val assistant : model:string -> t
val key : t -> string
val to_json : t -> Yojson.Basic.t

(** Raises [Jsonkit.Of_json_error] for an author who lacks a key, a name or a colour. *)
val of_json : Yojson.Basic.t -> t
val t_jsonschema : Yojson.Basic.t
