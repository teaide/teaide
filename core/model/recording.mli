(** A replay script: the recorded replies of a model, which people write by hand too. What does not fit is left out. *)

(** Text as a script writes it: a string, or its lines. *)
module Lines : sig
  type t = string

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

type wait = Never | Seconds of float
type counted = Estimated
type estimate = { input : int; output : int }

type turn = {
  reply : Lines.t option;
  thinking : Lines.t option;
  input : int option;
  output : int option;
  cached : int option;
  written : int option;
  counted : counted option;
  wait : wait option;
  estimated : estimate option;  (** What the prompt and the reply would be by their length. *)
  model : string option;
}

type part = { part : string option; turns : turn list option; again : turn list option }
type goal = { goal : string option; planner : turn list option; parts : part list option }
type question = { question : string option; turns : turn list option }
type made = { widget : string option; turns : turn list option }
type arranged = { words : string option; turns : turn list option }
type critiqued = { subject : string option; turns : turn list option }

(** Who answers, where the script plays someone. *)
type agent = { name : string option; brand : string option; model : string option }

type t = {
  agent : agent option;
  goals : goal list option;
  questions : question list option;
  widgets : made list option;
  arrangements : arranged list option;
  resolutions : arranged list option;
  critiques : critiqued list option;
}

val estimate_to_json : estimate -> Yojson.Basic.t
val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
val empty : t

(** The names of the fields above. *)
val own : string list
