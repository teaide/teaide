(** What a message to the Messages API or to Claude Code holds. *)

(** How long the provider keeps the prompt up to here. *)
type cache

val ephemeral : cache

type t

val text : ?cached:cache -> string -> t
val image : media:string -> string -> t
(** The picture's bytes in base64. *)

(** Plain words, or words and pictures in their order. *)
type content = Words of string | Blocks of t list

type role = User | Assistant
type message = { role : role; content : content }

val role : Llm.role -> role
val cache_to_json : cache -> Yojson.Basic.t
val to_json : t -> Yojson.Basic.t
val message_to_json : message -> Yojson.Basic.t
