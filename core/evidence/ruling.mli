(** A person's ruling on a staged change, as the journal recorded it; built only from a [review.ruled] event. *)

(** What the person decided. *)
type verdict = Approves | Asks_changes of string

type t = private { by : Person.t; role : Protocol.team_role; verdict : verdict; at : float; seq : int }

val of_event : Protocol.event -> (string * t) option

val to_json : t -> Yojson.Safe.t
