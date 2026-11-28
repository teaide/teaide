(** A goal as a continuable session, as the log tells it: its turns (the goal itself, then each follow-up), where the
    latest one stands, and what a follow-up or a rewind may do next. A follow-up comes after any ending; a rewind drops
    the latest follow-up once it ended, never the goal's own turn. *)

(** One turn: its number (0 for the goal itself), the person's words, whom it went to, and the agents and diffs it
    brought. *)
type turn = { number : int; text : string; target : Protocol.follow_target; agents : Protocol.agent_id list; diffs : Protocol.diff_id list }

(** Where the latest turn stands. *)
type standing = Starting | Running | Needs_you of int | Ended of Protocol.goal_ending

(** A turn that ended, and how. *)
type settled = { turn : turn; ending : Protocol.goal_ending }

type t = private { goal : Protocol.goal_id; latest : turn; standing : standing; earlier : settled list  (** Newest first. *) }

(** Evidence that a session takes a follow-up now, and the number of the turn it starts. *)
type followable = private { session : t; next : int }

(** Evidence that the latest turn can be rewound, and the turn the session goes back to. *)
type rewindable = private { from : t; dropped : turn; back : settled }

type refusal = Unknown | Still_running | Opening_only

val of_events : Protocol.goal_id -> Protocol.event list -> t option
val followable : t option -> (followable, refusal) result
val rewindable : t option -> (rewindable, refusal) result
val turns : t -> turn list
