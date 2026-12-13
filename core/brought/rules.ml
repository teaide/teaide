type running = Asks_me | Asks_its_owner | Allowed_in_lane
type project_skills = Project_skills_on | Project_skills_off
type own_skills = Own_skills_allowed | Own_skills_not_here
type cap = No_cap | Capped of Tokens.t
type brought = { running : running; project_skills : project_skills; own_skills : own_skills; cap : cap }
type t = Room_agent_only | Bring_own of brought

let opened = { running = Asks_me; project_skills = Project_skills_on; own_skills = Own_skills_allowed; cap = No_cap }

let of_protocol : Protocol.room_agents -> t = function
  | Room_agent_only -> Room_agent_only
  | Bring_own { rules } ->
      Bring_own
        {
          running =
            (match rules.running with Running_asks_me -> Asks_me | Running_asks_its_owner -> Asks_its_owner | Running_allowed_in_lane -> Allowed_in_lane);
          project_skills = (match rules.project_skills with Project_skills_on -> Project_skills_on | Project_skills_off -> Project_skills_off);
          own_skills = (match rules.own_skills with Own_skills_allowed -> Own_skills_allowed | Own_skills_not_here -> Own_skills_not_here);
          cap = Option.fold ~none:No_cap ~some:(fun cap -> Capped cap) (Option.bind rules.cap Tokens.of_int);
        }

let to_protocol : t -> Protocol.room_agents = function
  | Room_agent_only -> Room_agent_only
  | Bring_own brought ->
      Bring_own
        {
          rules =
            {
              running =
                (match brought.running with
                | Asks_me -> Running_asks_me
                | Asks_its_owner -> Running_asks_its_owner
                | Allowed_in_lane -> Running_allowed_in_lane);
              project_skills = (match brought.project_skills with Project_skills_on -> Project_skills_on | Project_skills_off -> Project_skills_off);
              own_skills = (match brought.own_skills with Own_skills_allowed -> Own_skills_allowed | Own_skills_not_here -> Own_skills_not_here);
              cap = (match brought.cap with No_cap -> None | Capped cap -> Some (cap :> int));
            };
        }
