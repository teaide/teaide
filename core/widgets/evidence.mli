(** What the journal proves about each change an agent staged for review: who asked for it and when, which agent
    wrote it with which model, who approved it, where it stands, how to take it back, and what people said on its
    files. A row the journal cannot prove is absent, never guessed. *)

(** A person as the journal names them. *)
type person = { handle : string; name : string }

(** An approval, marked independent only when the journal proves the approver is not the one who asked. *)
type approval = private
  | Not_the_author of person  (** The asker is known and is someone else. *)
  | Approved_by of person  (** The asker is unknown, or is this person. *)

(** Who wrote the change: the agent, its title, and the model the goal ran on when the agent started, when known. *)
type writer = { agent : string; title : string; model : string option }

(** Where the change stands. *)
type standing =
  | Draft  (** Waiting for its approvals. *)
  | Signed  (** Approved, not merged yet. *)
  | Returned  (** Someone asked for changes. *)
  | Rejected  (** The person rejected the change outright. *)
  | Landed of string  (** Merged as this commit, which [git revert] takes back. *)

(** A comment a person left on a file the change touches: its id, where, the person's id and name, and what they said. *)
type comment = {
  id : Protocol.comment_id;
  path : string;
  quote : string;
  person : string;
  author : string;
  said : string;
  at : float;
  followed : int option;  (** The follow-up of the change's goal it became, once made an instruction after the goal ended. *)
}

type t = private {
  change : string;
  goal : string;
  claim : string;
  asker : person option;
  asked : float;  (** When the goal was created. *)
  writer : writer;
  approvals : approval list;  (** Each approver's latest ruling, in the order they first ruled. *)
  standing : standing;
  hunks : Protocol.hunk list;
  comments : comment list;
}

val approval : asker:person option -> person -> approval
val of_events : Protocol.event list -> t list
val to_json : t -> Yojson.Safe.t
