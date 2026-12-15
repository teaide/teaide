(** Someone in the session: the owner who started the core, or a guest they invited. *)

(** A display name: 1 to 40 characters of UTF-8 text without control characters, trimmed. *)
module Name : sig
  type t
  type refusal = Empty | Too_long | Not_text

  val of_string : string -> (t, [> `Name of refusal ]) result
  val to_string : t -> string
end

type t = private { id : Protocol.person_id; name : Name.t; colour : Colour.t; role : Protocol.role }

val make : id:Protocol.person_id -> name:Name.t -> colour:Colour.t -> role:Protocol.role -> t
val presented : ?item:string -> t -> Yojson.Safe.t
val to_json : t -> Yojson.Safe.t
