(** The plan an agent shows for its turn, as its calls told it, with the time each step took. *)

type t

(** The plan once the agent said it stands so, at a time of the log's clock. *)
val told : at:float -> Protocol.plan_step list -> t option -> t

(** When the agent first showed it. *)
val since : t -> float

(** Its steps as the chat draws them; once the turn is over none is still running. *)
val lines : over:[ `Over | `Going ] -> t -> Protocol.plan_line list
