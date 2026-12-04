(** The shared wheel of a running goal, as the log tells it (docs/collaboration.md, a shared wheel): who holds it, and
    the words people interject while its agents work, in the order they were said. The goal's asker holds it until
    someone with the steer right takes it or the holder hands it over. The holder's words, and everyone's while nobody
    holds it, go straight in (the policy); anyone else's wait until the holder lets them in. A word let in reaches an
    agent through the channel its session was given. *)

(** How far an interjection got. *)
type standing =
  | Waiting  (** In the queue, for the holder to let in. *)
  | Let_in of Protocol.let_in_by  (** Let in, not yet written to an agent's channel. *)
  | Reached of Protocol.agent_id  (** Written into this agent's channel. *)

(** One interjection. *)
type interjection = private {
  id : Protocol.interjection_id;
  by : Protocol.steerer;
  text : string;
  source : Protocol.interjection_source;
  agent : Protocol.agent_id option;  (** The agent it was meant for, when one was named. *)
  at : float;
  standing : standing;
}

type t

(** Why the wheel refuses. *)
type refusal =
  | Not_at_wheel of Protocol.steerer option  (** Only the holder (here, or nobody) may do that. *)
  | Unknown of Protocol.interjection_id
  | Settled of Protocol.interjection_id  (** It was let in already. *)

val of_events : Protocol.goal_id -> Protocol.event list -> t
val holder : t -> Protocol.steerer option

val said : t -> interjection list

val waiting : t -> interjection list

val admitted : t -> interjection list

val taken : t -> Protocol.steerer -> Protocol.body

val handed : t -> by:Protocol.steerer -> Protocol.steerer -> (Protocol.body, refusal) result

val interjected :
  t -> Protocol.interjection_id -> by:Protocol.steerer -> agent:Protocol.agent_id option -> Protocol.interjection_source -> string -> Protocol.body list

val let_in : t -> by:Protocol.steerer -> Protocol.interjection_id -> (Protocol.body, refusal) result
