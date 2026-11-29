(** What failed an agent, in plain words, and the step that can mend it. *)

(** The step to take next: run it again, set up a model, or read the log. *)
type next = Retry | Set_up_model | Open_log

type t = { said : string; next : next }

val of_reason : string -> t
val of_fault : Protocol.agent_fault -> t
val next_name : next -> string
