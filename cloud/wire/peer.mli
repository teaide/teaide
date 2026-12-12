(** A device of the account whose core is online now, and how to reach it. *)

type t = { device : Device.t; origin : Origin.t  (** The core's own loopback origin, for its [Origin] check. *); candidates : Candidate.t list }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
