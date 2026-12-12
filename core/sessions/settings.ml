type model = Project_model | Named of string
type autonomy = { commands : string list; tools : string list }
type edits = Autonomous | Ask_before_changes
type t = { model : model; budget : int; autonomy : autonomy; place : Protocol.workspace_place; skipped : string list; models : string list; patience : Watch.Patience.t; tuning : Tuning.t; edits : edits }
type widening = Same_or_narrower | Wider of autonomy

let overlaid t json =
  let open Yojson.Safe.Util in
  let texts key = Option.map (List.filter_map to_string_option) (to_option to_list (member key json)) in
  {
    model = Option.fold ~none:t.model ~some:(fun name -> Named name) (to_string_option (member "model" json));
    budget = Option.value ~default:t.budget (Option.bind (to_int_option (member "budget" json)) (fun budget -> if budget > 0 then Some budget else None));
    autonomy = { commands = Option.value ~default:t.autonomy.commands (texts "allow"); tools = Option.value ~default:t.autonomy.tools (texts "tools") };
    place = (match to_string_option (member "place" json) with Some "shared" -> Shared | Some "personal" -> Personal | Some _ | None -> t.place);
    skipped = Option.value ~default:t.skipped (texts "skip");
    models = Option.value ~default:t.models (texts "models");
    patience = Option.value ~default:t.patience (Option.bind (to_number_option (member "unresponsive_minutes" json)) Watch.Patience.of_minutes);
    tuning = (match member "tuning" json with `Assoc _ as tuning -> Tuning.overlaid t.tuning tuning | _ -> t.tuning);
    edits = (match to_string_option (member "edits" json) with Some "ask_before_changes" -> Ask_before_changes | Some "autonomous" -> Autonomous | Some _ | None -> t.edits);
  }

let defaults ~project ~person =
  let read file = match Yojson.Safe.from_file file with json -> json | exception (Sys_error _ | Yojson.Json_error _) -> `Assoc [] in
  List.fold_left overlaid
    {
      model = Project_model;
      budget = 400_000;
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
      (match read (List.fold_left Filename.concat project [ ".teaide"; "model.json" ]) with
      | `Assoc fields -> (
          match List.assoc_opt "steps" fields with Some (`Assoc _ as steps) -> `Assoc [ ("tuning", `Assoc [ ("steps", steps) ]) ] | _ -> `Assoc [])
      | _ -> `Assoc []);
      (match Trust.standing ~project with Trusted -> read (List.fold_left Filename.concat project [ ".teaide"; "agents.json" ]) | Untrusted _ -> `Assoc []);
      read (Filename.concat person "agents.json");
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

let json t =
  let strings items = `List (List.map (fun item -> `String item) items) in
  `Assoc
    [
      ("model", match t.model with Project_model -> `Null | Named name -> `String name);
      ("budget", `Int t.budget);
      ("allow", strings t.autonomy.commands);
      ("tools", strings t.autonomy.tools);
      ("place", `String (match t.place with Personal -> "personal" | Shared -> "shared"));
      ("models", strings t.models);
      ("unresponsive_minutes", `Float (Watch.Patience.seconds t.patience /. 60.));
      ("tuning", Tuning.json t.tuning);
      ("edits", `String (match t.edits with Autonomous -> "autonomous" | Ask_before_changes -> "ask_before_changes"));
    ]
