(** What a room's owner allows of the agents people bring (board L, Share → Agents). *)

(** Who answers when a brought agent runs code or reaches past the owner's computer. *)
type running = Asks_me | Asks_its_owner | Allowed_in_lane

type project_skills = Project_skills_on | Project_skills_off
type own_skills = Own_skills_allowed | Own_skills_not_here

(** A spend cap per person, in tokens a day. *)
type cap = No_cap | Capped of Tokens.t

type brought = { running : running; project_skills : project_skills; own_skills : own_skills; cap : cap }
type t = Room_agent_only | Bring_own of brought

(** People may bring their own: code asks the owner, project skills on, own skills allowed, no cap. *)
val opened : brought

val of_protocol : Protocol.room_agents -> t
val to_protocol : t -> Protocol.room_agents
