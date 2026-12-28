(** The questions agents put to the person: a decision, a run, a capability; and whether anybody still waits. *)

(** What is asked, which says what kind of answer it takes. *)
type kind = Decision | Run | Capability

type standing =
  | Unasked
  | Waits
  | Over  (** Answered, or whoever asked has stopped. *)

val standing : Protocol.event list -> kind -> Protocol.decision_id -> standing
