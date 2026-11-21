(** A paired device: a phone or a tablet that reaches the core with a credential of its own, on behalf of the owner. *)

type t = private { id : Protocol.device_id; name : Collab.Person.Name.t }

val make : id:Protocol.device_id -> name:Collab.Person.Name.t -> t
