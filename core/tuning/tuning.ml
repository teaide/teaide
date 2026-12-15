open Jsonkit.Primitives
open Derived.Lenient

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

module Knobs = struct
  (** A model a step names: null names none, anything unreadable leaves the one below. *)
  type model = Kept | Cleared | Named of string

  let model_of_json = function `Null -> Cleared | `String name -> Option.fold ~none:Cleared ~some:(fun name -> Named (Derived.Words.said name)) (Derived.Words.of_string name) | _ -> Kept
  let model_to_json = function Kept | Cleared -> `Null | Named name -> `String name

  type judge = As_below | Judge of critic

  let judge_of_json = function
    | `Null -> Judge Maker_model
    | `String "none" -> Judge No_critic
    | `String name -> Option.fold ~none:As_below ~some:(fun name -> Judge (Critic_named (Derived.Words.said name))) (Derived.Words.of_string name)
    | _ -> As_below

  let judge_to_json = function As_below | Judge Maker_model -> `Null | Judge No_critic -> `String "none" | Judge (Critic_named name) -> `String name

  type models = {
    planner : model; [@default Kept]
    part : model; [@default Kept]
    maker : model; [@default Kept]
    arranger : model; [@default Kept]
    critic : judge; [@default As_below]
  }
  [@@deriving json]

  type t = {
    planner : string option; [@option]
    hints : Route.hints option; [@option]
    maker_attempts : int option; [@option]
    maker_fixes : int option; [@option]
    rules_cap : int option; [@option]
    skills_cap : int option; [@option]
    map_tokens : int option; [@option]
    widget_space : int option; [@option]
    layer_space : int option; [@option]
    agent_space : int option; [@option]
    steps : models option; [@option]
  }
  [@@deriving json]

  let of_models models =
    {
      planner = None;
      hints = None;
      maker_attempts = None;
      maker_fixes = None;
      rules_cap = None;
      skills_cap = None;
      map_tokens = None;
      widget_space = None;
      layer_space = None;
      agent_space = None;
      steps = Some models;
    }
end

let overlaid t (knobs : Knobs.t) =
  {
    guidance =
      Option.value ~default:t.guidance
        (Option.bind (Option.bind knobs.planner Derived.Words.of_string) (fun words ->
             let file = Derived.Words.said words in
             match Filename.is_relative file with
             | true -> None
             | false -> (
                 match In_channel.with_open_bin file In_channel.input_all with
                 | text -> Some (Guidance_from { file; text })
                 | exception Sys_error _ -> None)));
    hints = Option.value ~default:t.hints knobs.hints;
    effort =
      Option.value ~default:t.effort
        (Effort.make ~attempts:(Option.value ~default:t.effort.attempts knobs.maker_attempts) ~fixes:(Option.value ~default:t.effort.fixes knobs.maker_fixes));
    caps =
      Option.value ~default:t.caps
        (Caps.make
           ~rules:(Option.value ~default:t.caps.rules knobs.rules_cap)
           ~skills:(Option.value ~default:t.caps.skills knobs.skills_cap)
           ~map:(Option.value ~default:t.caps.map knobs.map_tokens));
    space =
      Option.value ~default:t.space
        (Space.make
           ~widget:(Option.value ~default:t.space.widget knobs.widget_space)
           ~layer:(Option.value ~default:t.space.layer knobs.layer_space)
           ~agent:(Option.value ~default:t.space.agent knobs.agent_space));
    steps =
      Option.fold ~none:t.steps
        ~some:(fun (models : Knobs.models) ->
          let step (model : Knobs.model) kept = match model with Kept -> kept | Cleared -> None | Named name -> Some name in
          {
            planner = step models.planner t.steps.planner;
            part = step models.part t.steps.part;
            maker = step models.maker t.steps.maker;
            arranger = step models.arranger t.steps.arranger;
            critic = (match models.critic with As_below -> t.steps.critic | Judge critic -> critic);
          })
        knobs.steps;
  }

let knobs t =
  let step = Option.fold ~none:Knobs.Cleared ~some:(fun name -> Knobs.Named name) in
  {
    Knobs.planner = (match t.guidance with Stock_guidance -> None | Guidance_from { file; _ } -> Some file);
    hints = Some t.hints;
    maker_attempts = Some t.effort.attempts;
    maker_fixes = Some t.effort.fixes;
    rules_cap = Some t.caps.rules;
    skills_cap = Some t.caps.skills;
    map_tokens = Some t.caps.map;
    widget_space = Some t.space.widget;
    layer_space = Some t.space.layer;
    agent_space = Some t.space.agent;
    steps =
      Some
        {
          planner = step t.steps.planner;
          part = step t.steps.part;
          maker = step t.steps.maker;
          arranger = step t.steps.arranger;
          critic = Judge t.steps.critic;
        };
  }
