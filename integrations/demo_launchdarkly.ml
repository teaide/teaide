open Jsonkit.Primitives

type maintainer = { name : string } [@@deriving to_json, jsonschema]
type variant = { id : string [@key "_id"]; value : bool; name : string } [@@deriving to_json, jsonschema]
type weight = { variation : int; weight : int } [@@deriving to_json, jsonschema]
type rollout = { context_kind : string [@key "contextKind"]; variations : weight list } [@@deriving to_json, jsonschema]
type fallthrough = { variation : int option; [@option] [@drop_default] rollout : rollout option; [@option] [@drop_default] } [@@deriving to_json, jsonschema]

type clause = {
  id : string; [@key "_id"]
  context_kind : string; [@key "contextKind"]
  attribute : string;
  op : string;
  values : string list;
  negate : bool;
}
[@@deriving to_json, jsonschema]

type rule = { id : string [@key "_id"]; description : string; variation : int; clauses : clause list } [@@deriving to_json, jsonschema]
type target = { variation : int; context_kind : string [@key "contextKind"]; values : string list } [@@deriving to_json, jsonschema]

type flag = {
  key : string;
  name : string;
  kind : string;
  tags : string list;
  temporary : bool;
  archived : bool;
  deprecated : bool;
  maintainer : maintainer;
  on : bool;
  description : string option; [@option] [@drop_default]
  environment_key : string option; [@key "environmentKey"] [@option] [@drop_default]
  last_modified : string option; [@key "lastModified"] [@option] [@drop_default]
  variations : variant list option; [@option] [@drop_default]
  off_variation : int option; [@key "offVariation"] [@option] [@drop_default]
  fallthrough : fallthrough option; [@option] [@drop_default]
  rules : rule list option; [@option] [@drop_default]
  targets : target list option; [@option] [@drop_default]
  prerequisites : Derived.Foreign.t list option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type flags = { items : flag list; environment_key : string [@key "environmentKey"]; total_count : int [@key "totalCount"]; has_more : bool [@key "hasMore"] }
[@@deriving to_json, jsonschema]

type project = { key : string; name : string; tags : string list } [@@deriving to_json, jsonschema]
type projects = { items : project list; total_count : int [@key "totalCount"]; has_more : bool [@key "hasMore"] } [@@deriving to_json, jsonschema]
type environment = { key : string; name : string; critical : bool } [@@deriving to_json, jsonschema]

type project_detail = {
  key : string;
  name : string;
  environments : environment list;
  environment_total_count : int; [@key "environmentTotalCount"]
  has_more : bool; [@key "hasMore"]
}
[@@deriving to_json, jsonschema]

type status = { name : string; last_requested : string [@key "lastRequested"]; on : bool } [@@deriving to_json, jsonschema]
type statuses = { exists : bool; key : string; environments : status Derived.Keyed.t } [@@deriving to_json, jsonschema]

type project_query = {
  project_key : string option; [@key "projectKey"] [@option] [@description "The project key"]
  query : string option; [@option] [@description "Searches name or key"]
}
[@@deriving of_json, jsonschema]

type flag_query = {
  project_key : string; [@key "projectKey"] [@description "The project key"]
  env : string; [@description "The environment key, e.g. production"]
  flag_key : string option; [@key "flagKey"] [@option] [@description "One flag, with its full targeting"]
  query : string option; [@option] [@description "Searches flag names and keys"]
  include_description : Derived.Flag.t option; [@key "includeDescription"] [@option] [@description "Also return each flag's description"]
  offset : int option; [@option] [@description "Where the page starts"]
}
[@@deriving of_json, jsonschema]

type status_query = {
  project_key : string; [@key "projectKey"] [@description "The project key"]
  flag_key : string; [@key "flagKey"] [@description "The flag key"]
  all_envs : Derived.Flag.t option; [@key "allEnvs"] [@option] [@description "Every environment, not only the critical ones"]
}
[@@deriving of_json, jsonschema]

type toggle = {
  project_key : string; [@key "projectKey"] [@description "The project key"]
  flag_key : string; [@key "flagKey"] [@description "The flag key"]
  env : string; [@description "The environment key, e.g. production"]
  on : Derived.Flag.t; [@description "True turns targeting on, false turns it off"]
}
[@@deriving of_json, jsonschema]

type share = { variation_index : int [@key "variationIndex"]; percent : int } [@@deriving of_json, jsonschema]

type rollout_change = {
  project_key : string; [@key "projectKey"] [@description "The project key"]
  flag_key : string; [@key "flagKey"] [@description "The flag key"]
  env : string; [@description "The environment key, e.g. production"]
  variation_index : int option; [@key "variationIndex"] [@option] [@description "Serve this one variation to everyone"]
  weights : share list option; [@option] [@description "A percentage rollout: [{variationIndex, percent}], summing to 100"]
}
[@@deriving of_json, jsonschema]

let tools (world : World.Launchdarkly.t) =
  let ( let* ) = Result.bind in
  let flags = ref world.flags in
  let now () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
  in
  let failure code id text = { Tool.code; id = `String id; text } in
  let project key = if key = world.project then Ok () else Error (Tool.unknown "project" (`String key)) in
  let environment wanted =
    Option.to_result ~none:(Tool.unknown "environment" (`String wanted))
      (List.find_map
         (fun (key, name) -> if key = wanted || String.lowercase_ascii name = String.lowercase_ascii wanted then Some key else None)
         world.environments)
  in
  let found key =
    Option.to_result ~none:(Tool.unknown "flag" (`String key)) (List.find_opt (fun (flag : World.Launchdarkly.flag) -> flag.key = key) !flags)
  in
  let serving (flag : World.Launchdarkly.flag) env = Option.to_result ~none:(Tool.unknown "environment" (`String env)) (List.assoc_opt env flag.environments) in
  let summary (flag : World.Launchdarkly.flag) (served : World.Launchdarkly.serving) =
    {
      key = flag.key; name = flag.name; kind = "boolean"; tags = flag.tags; temporary = true; archived = false; deprecated = false;
      maintainer = { name = flag.maintainer }; on = (served.state = `On); description = None; environment_key = None; last_modified = None;
      variations = None; off_variation = None; fallthrough = None; rules = None; targets = None; prerequisites = None;
    }
  in
  let detailed (flag : World.Launchdarkly.flag) env (served : World.Launchdarkly.serving) =
    let fallthrough =
      match served.rollout with
      | percent when percent >= 100 -> { variation = Some 0; rollout = None }
      | percent when percent <= 0 -> { variation = Some 1; rollout = None }
      | percent ->
          { variation = None; rollout = Some { context_kind = "user"; variations = [ { variation = 0; weight = percent * 1000 }; { variation = 1; weight = (100 - percent) * 1000 } ] } }
    in
    let rules =
      List.mapi
        (fun i (rule : World.Launchdarkly.rule) ->
          let id kind = Printf.sprintf "%s-%s-%d" flag.key kind (i + 1) in
          {
            id = id "rule"; description = rule.description; variation = 0;
            clauses = [ { id = id "clause"; context_kind = "user"; attribute = rule.attribute; op = rule.op; values = rule.values; negate = false } ];
          })
        served.rules
    in
    {
      (summary flag served) with description = Some flag.description; environment_key = Some env; last_modified = Some served.updated;
      variations = Some [ { id = flag.key ^ "-true"; value = true; name = "On" }; { id = flag.key ^ "-false"; value = false; name = "Off" } ];
      off_variation = Some 1; fallthrough = Some fallthrough; rules = Some rules;
      targets = Some (match served.targets with [] -> [] | values -> [ { variation = 0; context_kind = "user"; values } ]);
      prerequisites = Some [];
    }
  in
  let changed ~project_key ~flag_key ~env change =
    let* () = project project_key in
    let* env = environment env in
    let* flag = found flag_key in
    let* served = serving flag env in
    let served = { (change served) with World.Launchdarkly.updated = now () } in
    let flag = { flag with environments = List.map (fun (key, other) -> (key, if key = env then served else other)) flag.environments } in
    flags := List.map (fun (other : World.Launchdarkly.flag) -> if other.key = flag.key then flag else other) !flags;
    Ok (detailed flag env served)
  in
  [
    Tool.typed ~name:"get-projects" ~about:"Without projectKey: list projects. With projectKey: one project and its environments."
      ~answer:(Derived.alternatives [ projects_jsonschema; project_detail_jsonschema ]) Tool.Reads
      { schema = project_query_jsonschema; of_json = project_query_of_json }
      (function `Projects projects -> projects_to_json projects | `Project detail -> project_detail_to_json detail)
      (fun ({ project_key; _ } : project_query) ->
        match project_key with
        | None -> Ok (`Projects { items = [ { key = world.project; name = world.title; tags = [] } ]; total_count = 1; has_more = false })
        | Some key ->
            let* () = project key in
            let environments = List.mapi (fun i (key, name) -> { key; name; critical = i = 0 }) world.environments in
            Ok (`Project { key = world.project; name = world.title; environments; environment_total_count = List.length environments; has_more = false }));
    Tool.typed ~name:"get-flags"
      ~about:"Without flagKey: a summary per flag in one environment. With flagKey: one flag in env with its targeting tree and variations."
      ~answer:(Derived.alternatives [ flags_jsonschema; flag_jsonschema ]) Tool.Reads
      { schema = flag_query_jsonschema; of_json = flag_query_of_json }
      (function `Flags flags -> flags_to_json flags | `Flag detail -> flag_to_json detail)
      (fun ({ project_key; env; flag_key; query; include_description; _ } : flag_query) ->
        let* () = project project_key in
        let* env = environment env in
        match flag_key with
        | Some key ->
            let* flag = found key in
            Result.map (fun served -> `Flag (detailed flag env served)) (serving flag env)
        | None ->
            let query = Option.value ~default:"" query in
            let items =
              List.filter_map
                (fun (flag : World.Launchdarkly.flag) ->
                  if Demo_work.contains query [ flag.key ] || Demo_work.contains query [ flag.name ] then
                    Option.map
                      (fun served ->
                        let brief = summary flag served in
                        match include_description with Some Derived.Flag.On -> { brief with description = Some flag.description } | Some Off | None -> brief)
                      (Result.to_option (serving flag env))
                  else None)
                !flags
            in
            Ok (`Flags { items; environment_key = env; total_count = List.length !flags; has_more = false }));
    Tool.typed ~name:"get-flag-status-across-envs" ~about:"Whether a flag is still evaluated, and where: its lifecycle status per environment."
      ~answer:statuses_jsonschema Tool.Reads { schema = status_query_jsonschema; of_json = status_query_of_json } statuses_to_json
      (fun ({ project_key; flag_key; _ } : status_query) ->
        let* () = project project_key in
        let* flag = found flag_key in
        let environments =
          List.map
            (fun (env, (served : World.Launchdarkly.serving)) ->
              let name = match served.state with `Off -> "inactive" | `On when served.rollout >= 100 -> "launched" | `On -> "active" in
              (env, { name; last_requested = served.updated; on = (served.state = `On) }))
            flag.environments
        in
        Ok { exists = true; key = flag.key; environments = Derived.Keyed.Keyed environments });
    Tool.typed ~name:"toggle-flag" ~about:"Turn a feature flag's targeting on or off in a specific environment."
      ~answer:flag_jsonschema Tool.Changes { schema = toggle_jsonschema; of_json = toggle_of_json } flag_to_json
      (fun ({ project_key; flag_key; env; on } : toggle) ->
        let state = match on with Derived.Flag.On -> `On | Off -> `Off in
        changed ~project_key ~flag_key ~env (fun served -> { served with state }));
    Tool.typed ~name:"update-rollout" ~about:"Change a flag's default rule to a percentage rollout or a single variation in one environment."
      ~answer:flag_jsonschema Tool.Changes { schema = rollout_change_jsonschema; of_json = rollout_change_of_json } flag_to_json
      (fun ({ project_key; flag_key; env; variation_index; weights } : rollout_change) ->
        let* rollout =
          match (weights, variation_index) with
          | Some weights, _ ->
              let share index = List.fold_left (fun sum (weight : share) -> if weight.variation_index = index then sum + weight.percent else sum) 0 weights in
              let on = share 0 in
              let total = on + share 1 in
              if total = 100 then Ok on else Error (failure "invalid_weights" (string_of_int total) "The weights must sum to 100")
          | None, Some 0 -> Ok 100
          | None, Some 1 -> Ok 0
          | None, Some other -> Error (failure "unknown_variation" (string_of_int other) "A boolean flag has variations 0 and 1")
          | None, None -> Error (failure "missing_argument" "weights" "Pass weights or variationIndex")
        in
        changed ~project_key ~flag_key ~env (fun served -> { served with rollout }));
  ]

let servers (world : World.t) = [ ("launchdarkly", fun () -> tools world.launchdarkly) ]
