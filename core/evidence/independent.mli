(** An approval by someone who neither asked for the change nor operated its agents; built only by [of_ruling]. *)

type t = private { approver : Person.t; at : float; seq : int }

val of_ruling : asker:Person.t -> operators:Person.t list -> Ruling.t -> t option

val to_json : t -> Yojson.Safe.t
