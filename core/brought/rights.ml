type reach = One_chat | Whole_project
type guest = { role : Team.Role.t; reach : reach }
type running = Ask_room_owner | Ask_agent_owner | Run_in_lane
type sight = Its_chat | Chats_its_owner_sees

type t = {
  sight : sight;
  running : running;
  project_skills : Rules.project_skills;
  own_skills : Terms.skills;
  requests : Terms.requests;
  cap : Tokens.t;
}

type refusal = Room_agent_only | Cannot_drive of Team.Role.t

let effective (rules : Rules.t) (guest : guest) (terms : Terms.t) =
  match (rules, guest.role) with
  | Room_agent_only, _ -> Error Room_agent_only
  | Bring_own _, ((Guest | Member) as role) -> Error (Cannot_drive role)
  | Bring_own room, ((Builder | Approver) as role) ->
      let running =
        match (room.running, role) with
        | Asks_me, _ | (Asks_its_owner | Allowed_in_lane), (Guest | Member | Builder) -> Ask_room_owner
        | Asks_its_owner, Approver -> Ask_agent_owner
        | Allowed_in_lane, Approver -> Run_in_lane
      in
      Ok
        {
          sight = (match (guest.reach, terms.sight) with Whole_project, Every_chat_you_see -> Chats_its_owner_sees | One_chat, _ | _, This_chat -> Its_chat);
          running;
          project_skills = room.project_skills;
          own_skills = (match room.own_skills with Own_skills_not_here -> Skills_off | Own_skills_allowed -> terms.skills);
          requests = terms.requests;
          cap = (match room.cap with No_cap -> terms.spend | Capped cap -> Tokens.smaller cap terms.spend);
        }
