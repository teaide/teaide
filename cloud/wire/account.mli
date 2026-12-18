(** A person's account on a cloud server: one per identity they sign in with. *)

(** [a_] and 32 hex digits. *)
module Id : Ident.S

type t = { id : Id.t; name : Name.t }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
