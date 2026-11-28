(** Whether each running agent is heard from. An agent that shows no sign of life for longer than its patience,
    while nothing waits on the person, is not responding until it is heard from again. *)

(** How long an agent may stay quiet before it counts as not responding. *)
module Patience : sig
  type t

  val default : t
  val of_minutes : float -> t option
  val seconds : t -> float
end

type t

(** What the core sees an agent do. *)
type signal =
  | Began of Protocol.agent_wait  (** It started waiting on the model, on a tool, or on its own work. *)
  | Heard  (** A sign of life: a reply, a tool's answer, an event of it. *)
  | Asked_person  (** It waits for the person, which is never a hang. *)
  | Gone  (** It ended. *)

(** A change of an agent's standing, to journal. *)
type transition =
  | Went_quiet of { agent : Protocol.agent_id; minutes : int; waiting : Protocol.agent_wait }
  | Came_back of Protocol.agent_id

val empty : t
val watched : t -> Protocol.agent_id -> Patience.t -> at:float -> t
val signal : t -> Protocol.agent_id -> at:float -> signal -> t * transition list
val tick : t -> now:float -> t * transition list
