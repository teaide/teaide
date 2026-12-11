(** The evidence for one staged change, derived only from the journal. *)

(** Who asked for the change, when, and in which words. *)
type ask = { by : Person.t option; at : float; words : string }

(** The turns an agent took at one step on one model, as its [budget.tick] events count them. *)
type turns = { step : Protocol.turn_step option; model : string; turns : int }

(** An agent that worked on the change: its id, its title, and its turns by step and model. *)
type writer = { agent : string; title : string; turns : turns list }

(** Who wrote the change. *)
type origin =
  | Agent_written of { goal : string; ask : ask; author : writer; above : writer list; branch : string option }
      (** By the agent [author], under the agents that spawned it, for the goal [goal]. *)
  | Person_written  (** By a person in the editor; the journal does not name them. *)
  | Widget_written of { widget : string }  (** By a widget's contained command, staged for review (D111). *)

(** How much of a file changed. *)
type lines =
  | Counted of { added : int; removed : int }  (** Lines added and removed, from the hunk's text before and after. *)
  | Not_shown  (** A binary or oversized file the hunks do not carry. *)

(** A file the change touches. *)
type file = { path : string; lines : lines }

(** What a command the agent ran was. *)
type check_kind = Test | Command

(** A command the writing agent ran before it staged the change, and how it exited. *)
type check = { agent : string; command : string; code : int; kind : check_kind; at : float }

(** What teagent noted of a call of one of the change's agents: a file not kept, a cut search (R-T177, R-T181). *)
type note = { agent : string; note : Protocol.agent_note }

(** Whether text from outside steered a call, and which sources. *)
type steering = Plain | Steered of string list

(** How a consent was answered. *)
type answer = Unanswered | Answered of { grant : Protocol.grant; by : Person.t option; at : float }

(** A consent one of the change's agents asked for. *)
type consent = { id : string; agent : string; what : string; reach : Protocol.call_reach option; steering : steering; answer : answer }

(** Why the change has no independent approval. *)
type absence =
  | Asker_unknown  (** The journal does not say who asked, so independence cannot be shown. *)
  | Written_by_a_person  (** The author is a person the journal does not name. *)
  | Written_by_a_widget  (** A widget's command wrote it; the person allowed the call, not the change. *)
  | No_approval  (** Nobody's ruling in force approves it. *)
  | Only_insiders of Person.t list  (** Only the asker or the agents' operators approved it. *)

type independence = Independent of Independent.t | Absent of absence

(** Whether the merged change was taken back: the command that does it, and the later change that did. *)
type rollback = Available of string | Used of { command : string; change : string; commit : string; at : float }

(** Where the change ended. *)
type outcome =
  | Waiting
  | Accepted
  | Returned of string
  | Merged of { commit : string; at : float; rollback : rollback }

type t = private {
  change : string;
  claim : string;
  staged : float;
  origin : origin;
  files : file list;
  checks : check list;
  notes : note list;  (** In its JSON only when there is one, so records from before notes read the same. *)
  consents : consent list;
  operators : Person.t list;  (** People who steered the change's agents. *)
  rulings : Ruling.t list;  (** Every ruling on the change, in order. *)
  independence : independence;  (** Judged on the rulings in force when it merged, else now. *)
  outcome : outcome;
  cites : int list;  (** The [seq] of every event the record is derived from, ascending. *)
}

val of_events : Protocol.event list -> t list

val time : t -> float

val to_json : t -> Yojson.Safe.t
