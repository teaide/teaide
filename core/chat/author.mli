(** Who wrote an event of a conversation. A person's [key] is their checkout's id and their person id there, so
    authors from two machines never collide; [name] and [colour] travel with every event. *)

type t = private
  | Person of { key : string; name : string; colour : string }
  | Assistant of { model : string }  (** The read-only session that answers, and the model behind it. *)

type refusal = Not_object | Blank of string | Unknown_author of string

val person : key:string -> name:string -> colour:string -> t
val assistant : model:string -> t
val key : t -> string
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Author of refusal ]) result
