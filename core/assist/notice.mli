(** What the person hears about: an agent asks, wants consent, has a diff, hits a merge conflict, finishes or
    fails; a goal ends; a question is answered. A fold of the log, newest first. *)

(** What happened, with the ids the shell opens it by. *)
type about =
  | Asked of { decision : Protocol.decision_id; agent : Protocol.agent_id; question : string }
  | Consent of { consent : Protocol.consent_id; asker : Protocol.asker; call : Protocol.consent_call; said : string option }
      (** [said] names the real asker and the call, as the card at the control says it. *)
  | Staged of { diff : Protocol.diff_id; agent : Protocol.agent_id; claim : string }
  | Clashed of { diff : Protocol.diff_id; goal : Protocol.goal_id; files : string list }
  | Finished of { agent : Protocol.agent_id; summary : string }
  | Broke of { agent : Protocol.agent_id; fault : [ `Reason of string | `Fault of Protocol.agent_fault ] }
  | Ended of { goal : Protocol.goal_id; ending : Protocol.goal_ending }
  | Answered of { question : Protocol.question_id; text : string }

type t = private { seq : int; time : float; about : about }

val kind : about -> Protocol.notice_kind
val kinds : Protocol.notice_kind list
val feed : Protocol.event list -> t list
val json : Protocol.event list -> t list -> Yojson.Safe.t
