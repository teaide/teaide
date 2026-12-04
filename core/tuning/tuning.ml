type guidance = Stock_guidance | Guidance_from of { file : string; text : string }

module Effort = struct
  type t = { attempts : int; fixes : int }

  let make ~attempts ~fixes = match (attempts >= 1, fixes >= 0) with true, true -> Some { attempts; fixes } | _ -> None
  let stock = { attempts = 3; fixes = 2 }
end

module Caps = struct
  type t = { rules : int; skills : int; map : int }

  let make ~rules ~skills ~map = match (rules >= 0, skills >= 0, map >= 0) with true, true, true -> Some { rules; skills; map } | _ -> None
  let stock = { rules = 16_384; skills = 24_576; map = 2_500 }
end

module Space = struct
  type t = { widget : int; layer : int; agent : int }

  let make ~widget ~layer ~agent =
    match (widget >= 1024, layer >= 1024, agent >= 1024 * 1024) with true, true, true -> Some { widget; layer; agent } | _ -> None

  let stock = { widget = 32 * 1024 * 1024; layer = 16 * 1024 * 1024; agent = 64 * 1024 * 1024 }
end

type critic = Maker_model | Critic_named of string | No_critic
type steps = { planner : string option; part : string option; maker : string option; arranger : string option; critic : critic }
type t = { guidance : guidance; hints : Route.hints; effort : Effort.t; caps : Caps.t; space : Space.t; steps : steps }

let stock =
  {
    guidance = Stock_guidance;
    hints = Stock;
    effort = Effort.stock;
    caps = Caps.stock;
    space = Space.stock;
    steps =
      {
        planner = Some "claude-sonnet-5-5";
        part = None;
        maker = Some "claude-sonnet-5-5";
        arranger = Some "claude-haiku-5-5";
        critic = Critic_named "claude-haiku-5-5";
      };
  }

let overlaid t json =
  let open Yojson.Safe.Util in
  let named json key = Option.bind (to_string_option (member key json)) (fun text -> match String.trim text with "" -> None | text -> Some text) in
  let whole value key = Option.value ~default:value (to_int_option (member key json)) in
  {
    guidance =
      Option.value ~default:t.guidance
        (Option.bind (named json "planner") (fun file ->
             match Filename.is_relative file with
             | true -> None
             | false -> (
                 match In_channel.with_open_bin file In_channel.input_all with
                 | text -> Some (Guidance_from { file; text })
                 | exception Sys_error _ -> None)));
    hints = Option.value ~default:t.hints (Route.hints_of_json (member "hints" json));
    effort =
      Option.value ~default:t.effort
        (Effort.make ~attempts:(whole t.effort.attempts "maker_attempts") ~fixes:(whole t.effort.fixes "maker_fixes"));
    caps = Option.value ~default:t.caps (Caps.make ~rules:(whole t.caps.rules "rules_cap") ~skills:(whole t.caps.skills "skills_cap") ~map:(whole t.caps.map "map_tokens"));
    space = Option.value ~default:t.space (Space.make ~widget:(whole t.space.widget "widget_space") ~layer:(whole t.space.layer "layer_space") ~agent:(whole t.space.agent "agent_space"));
    steps =
      (match member "steps" json with
      | `Assoc _ as models ->
          let step key kept =
            match List.assoc_opt key (to_assoc models) with None -> kept | Some `Null -> None | Some (`String _) -> named models key | Some _ -> kept
          in
          {
            planner = step "planner" t.steps.planner;
            part = step "part" t.steps.part;
            maker = step "maker" t.steps.maker;
            arranger = step "arranger" t.steps.arranger;
            critic =
              (match List.assoc_opt "critic" (to_assoc models) with
              | Some `Null -> Maker_model
              | Some (`String "none") -> No_critic
              | Some (`String _) -> Option.fold ~none:t.steps.critic ~some:(fun name -> Critic_named name) (named models "critic")
              | Some _ | None -> t.steps.critic);
          }
      | _ -> t.steps);
  }

let json t =
  let named model = Option.fold ~none:`Null ~some:(fun name -> `String name) model in
  `Assoc
    [
      ("planner", match t.guidance with Stock_guidance -> `Null | Guidance_from { file; _ } -> `String file);
      ("hints", Route.json_of_hints t.hints);
      ("maker_attempts", `Int t.effort.attempts);
      ("maker_fixes", `Int t.effort.fixes);
      ("rules_cap", `Int t.caps.rules);
      ("skills_cap", `Int t.caps.skills);
      ("map_tokens", `Int t.caps.map);
      ("widget_space", `Int t.space.widget);
      ("layer_space", `Int t.space.layer);
      ("agent_space", `Int t.space.agent);
      ( "steps",
        `Assoc
          [
            ("planner", named t.steps.planner);
            ("part", named t.steps.part);
            ("maker", named t.steps.maker);
            ("arranger", named t.steps.arranger);
            ("critic", match t.steps.critic with Maker_model -> `Null | Critic_named name -> `String name | No_critic -> `String "none");
          ] );
    ]
