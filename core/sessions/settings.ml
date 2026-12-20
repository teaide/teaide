open Jsonkit.Primitives
open Derived.Lenient

type model = Project_model | Named of string
type autonomy = { commands : string list; tools : string list }
type edits = Autonomous | Ask_before_changes
type t = { model : model; budget : int; autonomy : autonomy; place : Protocol.workspace_place; skipped : string list; models : string list; patience : Watch.Patience.t; tuning : Tuning.t; edits : edits }
type widening = Same_or_narrower | Wider of autonomy

(** [agents.json], a person's or a project's: each setting where the file has one. *)
module File = struct
  type place = Shared [@name "shared"] | Personal [@name "personal"] [@@deriving json] [@@compact_variants]
  type editing = Ask [@name "ask_before_changes"] | Free [@name "autonomous"] [@@deriving json] [@@compact_variants]

  type t = {
    model : string option; [@option]
    budget : int option; [@option]
    allow : string list option; [@option]
    tools : string list option; [@option]
    place : place option; [@option]
    skip : string list option; [@option] [@drop_default]
    models : string list option; [@option]
    unresponsive_minutes : float option; [@option]
    tuning : Tuning.Knobs.t option; [@option]
    edits : editing option; [@option]
  }
  [@@deriving json]

  let empty =
    { model = None; budget = None; allow = None; tools = None; place = None; skip = None; models = None; unresponsive_minutes = None; tuning = None; edits = None }
end

(** The models of the steps, as [model.json] may name them. *)
type steps = { steps : Tuning.Knobs.models option [@option] } [@@deriving of_json]

let overlaid t (file : File.t) =
  {
    model = Option.fold ~none:t.model ~some:(fun name -> Named name) file.model;
    budget = Option.value ~default:t.budget (Option.bind file.budget (fun budget -> if budget > 0 then Some budget else None));
    autonomy = { commands = Option.value ~default:t.autonomy.commands file.allow; tools = Option.value ~default:t.autonomy.tools file.tools };
    place = Option.fold ~none:t.place ~some:(fun (place : File.place) : Protocol.workspace_place -> match place with Shared -> Shared | Personal -> Personal) file.place;
    skipped = Option.value ~default:t.skipped file.skip;
    models = Option.value ~default:t.models file.models;
    patience = Option.value ~default:t.patience (Option.bind file.unresponsive_minutes Watch.Patience.of_minutes);
    tuning = Option.fold ~none:t.tuning ~some:(Tuning.overlaid t.tuning) file.tuning;
    edits = Option.fold ~none:t.edits ~some:(fun (edits : File.editing) -> match edits with Ask -> Ask_before_changes | Free -> Autonomous) file.edits;
  }

let defaults ~project ~person =
  let read of_json file =
    Option.bind
      (match Yojson.Safe.from_file file with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None)
      (fun json -> Result.to_option (Derived.read of_json json))
  in
  let file path = Option.value ~default:File.empty (read File.of_json path) in
  List.fold_left overlaid
    {
      model = Project_model;
      budget = 1_500_000;
      autonomy =
        {
          commands = [ "npm test"; "npm run lint"; "npx tsc"; "npx vitest"; "dune build"; "dune test"; "git status"; "git diff"; "git log"; "ls"; "cat" ];
          tools = [];
        };
      place = Personal;
      skipped = [ "workspace"; "files"; "debug"; "telemetry" ];
      models = [];
      patience = Watch.Patience.default;
      tuning = Tuning.stock;
      edits = Autonomous;
    }
    [
      { File.empty with tuning = Option.map Tuning.Knobs.of_models (Option.bind (read steps_of_json (List.fold_left Filename.concat project [ ".teaide"; "model.json" ])) (fun file -> file.steps)) };
      (match Trust.standing ~project with Trusted -> file (List.fold_left Filename.concat project [ ".teaide"; "agents.json" ]) | Untrusted _ -> File.empty);
      file (Filename.concat person "agents.json");
    ]

let applied t (setting : Protocol.session_setting) =
  match setting with
  | Uses_model { model } -> { t with model = Option.fold ~none:Project_model ~some:(fun name -> Named name) model }
  | Spends_up_to { budget } -> { t with budget = max 1 budget }
  | Runs_freely { commands; tools } -> { t with autonomy = { commands; tools } }
  | Lands_in { place } -> { t with place }

let stack goal events =
  List.fold_left
    (fun stack (event : Protocol.event) ->
      match event.body with
      | Session_set set when set.goal = goal -> set.setting :: stack
      | Session_undone undone when undone.goal = goal -> (match stack with [] -> [] | _ :: rest -> rest)
      | _ -> stack)
    [] events

let of_events t goal events = List.fold_left applied t (List.rev (stack goal events))
let newest goal events = List.nth_opt (stack goal events) 0

let widening t (setting : Protocol.session_setting) =
  match setting with
  | Uses_model _ | Spends_up_to _ | Lands_in _ -> Same_or_narrower
  | Runs_freely { commands; tools } -> (
      let added before after = List.filter (fun item -> not (List.mem item before)) after in
      match (added t.autonomy.commands commands, added t.autonomy.tools tools) with
      | [], [] -> Same_or_narrower
      | commands, tools -> Wider { commands; tools })

let frees autonomy ~command =
  Option.bind (Result.to_option (Command_line.parse command)) (fun command ->
      Option.map Command_line.to_string
        (Command_line.allowed_by (List.filter_map (fun entry -> Result.to_option (Command_line.parse entry)) autonomy.commands) command))

let frees_tool autonomy ~integration ~tool =
  List.find_opt (fun pattern -> pattern = integration ^ "." ^ tool || pattern = integration ^ ".*") autonomy.tools

let cheaper t ~current =
  let rec after = function first :: next :: _ when first = current -> Some next | _ :: rest -> after rest | [] -> None in
  after t.models

let file t =
  {
    File.model = (match t.model with Project_model -> None | Named name -> Some name);
    budget = Some t.budget;
    allow = Some t.autonomy.commands;
    tools = Some t.autonomy.tools;
    place = Some (match t.place with Personal -> Personal | Shared -> Shared);
    skip = None;
    models = Some t.models;
    unresponsive_minutes = Some (Watch.Patience.seconds t.patience /. 60.);
    tuning = Some (Tuning.knobs t.tuning);
    edits = Some (match t.edits with Autonomous -> Free | Ask_before_changes -> Ask);
  }
