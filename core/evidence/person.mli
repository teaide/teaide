(** A person as the journal names them: the handle that identifies them and the name they go by. *)

type t = { handle : string; name : string }

val of_steerer : Protocol.steerer -> t
val to_json : t -> Yojson.Safe.t
