(** What lets a guest through a door kept for a company: the cloud gives it to an account that signed in lately with a
    work account at the domain, for one door and one box key, and the host's core reads it back from the cloud itself. *)

type t

(** What a guest asks a pass for. *)
type wanted = { domain : Domain.t; door : Door.Id.t; box : Public_key.Box.t }

(** Whom a pass was given to, and what for. *)
type held = { wanted : wanted; email : Email.t; expires : float }

(** It, while it lasts at [now] and was given for exactly this. *)
val fits : now:float -> wanted -> held -> held option

val fresh : (int -> string) -> t
val secret : t -> string
val to_string : t -> string
val of_string : string -> t option
val wanted_to_json : wanted -> Yojson.Safe.t
val wanted_of_json : Yojson.Safe.t -> (wanted, [> `Cloud_wire of Decode.error ]) result
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
val held_to_json : held -> Yojson.Safe.t
val held_of_json : Yojson.Safe.t -> (held, [> `Cloud_wire of Decode.error ]) result
