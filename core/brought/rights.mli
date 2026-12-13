(** What a brought agent may do: the intersection of the room's rules, its owner's own rights in the room and her
    terms for it. Rights only narrow: no source gives more than it holds. *)

(** What an invite opens to the agent's owner. *)
type reach = One_chat | Whole_project

(** The agent's owner as the room knows her: her role and what her invite opens. *)
type guest = { role : Team.Role.t; reach : reach }

(** Who answers before the agent runs code or reaches past the owner's computer. *)
type running = Ask_room_owner | Ask_agent_owner | Run_in_lane

type sight = Its_chat | Chats_its_owner_sees

type t = private {
  sight : sight;
  running : running;
  project_skills : Rules.project_skills;
  own_skills : Terms.skills;
  requests : Terms.requests;
  cap : Tokens.t;  (** Tokens a day on its owner's account. *)
}

(** Why an agent cannot be brought here. *)
type refusal =
  | Room_agent_only  (** The room's owner takes no brought agents. *)
  | Cannot_drive of Team.Role.t  (** Its owner's role does not drive agents. *)

val effective : Rules.t -> guest -> Terms.t -> (t, refusal) result
