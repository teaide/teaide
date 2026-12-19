open Jsonkit.Primitives

type project = { id : int; name : string } [@@deriving to_json, jsonschema]
type projects = { results : project list } [@@deriving to_json, jsonschema]
type query_kind = Funnel [@name "FunnelsQuery"] | Trend [@name "TrendsQuery"] [@@deriving to_json, jsonschema] [@@compact_variants]
type query_source = { kind : query_kind } [@@deriving to_json, jsonschema]
type visualization = { kind : string; source : query_source } [@@deriving to_json, jsonschema]

type insight = {
  id : int;
  short_id : string;
  name : string;
  description : string;
  favorited : bool;
  last_modified_at : string;
  tags : string list;
  query : visualization;
}
[@@deriving to_json, jsonschema]

type 'a page = { count : int; next : string option; previous : string option; results : 'a list } [@@deriving to_json, jsonschema]
type rollout = { properties : Derived.Foreign.t list; rollout_percentage : int; variant : string option } [@@deriving to_json, jsonschema]
type filters = { groups : rollout list } [@@deriving to_json, jsonschema]

type flag = {
  id : int;
  key : string;
  name : string;
  active : bool;
  filters : filters;
  tags : string list;
  version : int;
  deleted : bool;
  status : string;
}
[@@deriving to_json, jsonschema]

type search = { search : string option [@option] [@description "Part of the name or description"]; limit : int option [@option] [@description "How many to return"] }
[@@deriving of_json, jsonschema]
type flags_search = { search : string option [@option] [@description "Part of the key or name"]; limit : int option [@option] [@description "How many to return"] }
[@@deriving of_json, jsonschema]

module Insight_id = struct
  type t = Key of string | Number of int

  let of_json = function
    | `String key -> Key key
    | `Int number -> Number number
    | json -> Jsonkit.of_json_error ~json "expected an insight's short ID or number"

  let to_json = function Key key -> `String key | Number number -> `Int number
  let t_jsonschema = Derived.alternatives [ string_jsonschema; int_jsonschema ]
end

type wanted = { id : Insight_id.t [@key "insightId"] [@description "The insight's numeric id or 8-character short_id"] }
[@@deriving of_json, jsonschema]
type format = Optimized [@name "optimized"] | Json [@name "json"] [@@deriving of_json, jsonschema] [@@compact_variants]
type run = {
  id : Insight_id.t; [@key "insightId"] [@description "The insight to run: its numeric id or short_id"]
  output_format : format option; [@option] [@description "optimized or json"]
}
[@@deriving of_json, jsonschema]

type identified = {
  id : Derived.Number.t; [@description "The flag's numeric ID"]
  version : int option; [@option] [@description "The version of the flag as it was read"]
}
[@@deriving of_json, jsonschema]

type change_rollout = {
  id : Derived.Number.t; [@description "The flag's numeric ID"]
  version : int option; [@option] [@description "The version of the flag as it was read"]
  condition_index : Derived.Number.t; [@description "Which release condition, from 0"]
  rollout_percentage : Derived.Number.t; [@description "0 to 100"]
}
[@@deriving of_json, jsonschema]

type funnel_step = { action_id : string; name : string; order : int; count : int; kind : string [@key "type"] } [@@deriving to_json, jsonschema]
type trend = { label : string; count : float; data : float list; labels : string list; days : string list } [@@deriving to_json, jsonschema]
type 'row answer = { insight : insight; results : 'row list } [@@deriving to_json, jsonschema]

let tools (world : World.Posthog.t) =
  let flags = ref (List.map (fun (flag : World.Posthog.flag) -> (flag, 1)) world.flags) in
  let failure code id text = { Tool.code; id; text } in
  let short id = Printf.sprintf "tx%06d" id in
  let summary (id, name, description, last_modified_at, shape) : insight =
    let kind = match shape with World.Posthog.Funnel _ -> Funnel | World.Posthog.Trend _ -> Trend in
    { id; short_id = short id; name; description; favorited = false; last_modified_at; tags = []; query = { kind = "InsightVizNode"; source = { kind } } }
  in
  let insight wanted =
    Option.to_result
      ~none:(failure "unknown_insight" (match wanted with Insight_id.Key key -> Tool.Named key | Number number -> Tool.Numbered number) "No such insight")
      (List.find_opt
         (fun (id, _, _, _, _) -> match wanted with Insight_id.Number n -> n = id | Key s -> s = string_of_int id || s = short id)
         world.insights)
  in
  let flag_json ((flag : World.Posthog.flag), version) : flag =
    let active = flag.active = `Active in
    {
      id = flag.id; key = flag.key; name = flag.name; active;
      filters = { groups = [ { properties = []; rollout_percentage = flag.rollout; variant = None } ] };
      tags = flag.tags; version; deleted = false; status = (match flag.active with `Active -> "ACTIVE" | `Inactive -> "INACTIVE");
    }
  in
  let changed (Derived.Number.Number id) wanted change =
    Result.bind
      (Option.to_result ~none:(Tool.unknown "feature_flag" (`Numbered id)) (List.find_opt (fun ((flag : World.Posthog.flag), _) -> flag.id = id) !flags))
      (fun (flag, version) ->
        match wanted with
        | Some given when given <> version -> Error (failure "version_conflict" (Tool.Numbered id) "The flag changed since it was read (409): read it again")
        | Some _ | None ->
            Result.map
              (fun next ->
                let entry = (next, if next = flag then version else version + 1) in
                flags := List.map (fun (((other : World.Posthog.flag), _) as kept) -> if other.id = id then entry else kept) !flags;
                flag_json entry)
              (change flag))
  in
  let listing results = { count = List.length results; next = None; previous = None; results } in
  let format_answer found =
    let (_, name, _, _, shape) = found in
    let insight = summary found in
    match shape with
    | World.Posthog.Funnel steps ->
        let results = List.mapi (fun order (step, count) -> { action_id = step; name = step; order; count; kind = "events" }) steps in
        answer_to_json funnel_step_to_json { insight; results }
    | Trend { start = hour, minute; step; values } ->
        let labels =
          List.mapi
            (fun i _ ->
              let at = (hour * 60) + minute + (i * step) in
              Printf.sprintf "%02d:%02d" (at / 60 mod 24) (at mod 60))
            values
        in
        let result = { label = name; count = List.fold_left ( +. ) 0. values; data = values; labels; days = labels } in
        answer_to_json trend_to_json { insight; results = [ result ] }
  in
  [
    Tool.typed ~name:"projects-get" ~about:"Fetches projects that the user has access to in the current organization."
      ~answer:projects_jsonschema Tool.Reads Derived.nothing projects_to_json
      (fun () -> Ok { results = [ { id = 1; name = world.project } ] });
    Tool.typed ~name:"insights-list" ~about:"List saved insights in the project: metadata only, not the query results."
      ~answer:(page_jsonschema insight_jsonschema) Tool.Reads { schema = search_jsonschema; of_json = search_of_json } (page_to_json insight_to_json)
      (fun ({ search; limit } : search) ->
        let search = Option.value ~default:"" search in
        let kept = List.filter (fun (_, name, description, _, _) -> Demo_work.contains search [ name; description ]) world.insights in
        let results = List.filteri (fun i _ -> i < Option.value ~default:100 limit) (List.map summary kept) in
        Ok { (listing results) with count = List.length kept });
    Tool.typed ~name:"insight-get" ~about:"A saved insight by its numeric id or short_id: metadata and query definition, not the results."
      ~answer:insight_jsonschema Tool.Reads { schema = wanted_jsonschema; of_json = wanted_of_json } insight_to_json
      (fun ({ id } : wanted) -> Result.map summary (insight id));
    Tool.typed ~name:"insight-query" ~about:"Execute a saved insight's query and return its results."
      ~answer:(Derived.alternatives [ answer_jsonschema funnel_step_jsonschema; answer_jsonschema trend_jsonschema ]) Tool.Reads
      { schema = run_jsonschema; of_json = run_of_json } format_answer
      (fun ({ id; _ } : run) -> insight id);
    Tool.typed ~name:"feature-flag-get-all" ~about:"Feature flags in the current project, with a search by key or name."
      ~answer:(page_jsonschema flag_jsonschema) Tool.Reads { schema = flags_search_jsonschema; of_json = flags_search_of_json } (page_to_json flag_to_json)
      (fun ({ search; _ } : flags_search) ->
        let search = Option.value ~default:"" search in
        Ok (listing (List.filter_map
          (fun (((flag : World.Posthog.flag), _) as entry) ->
            if Demo_work.contains search [ flag.key; flag.name ] then Some (flag_json entry) else None)
          !flags)));
    Tool.typed ~name:"feature-flag-enable" ~about:"Turn a feature flag on: sets active to true and changes nothing else."
      ~answer:flag_jsonschema Tool.Changes { schema = identified_jsonschema; of_json = identified_of_json } flag_to_json
      (fun ({ id; version } : identified) -> changed id version (fun flag -> Ok { flag with active = `Active }));
    Tool.typed ~name:"feature-flag-disable" ~about:"Turn a feature flag off: sets active to false and changes nothing else."
      ~answer:flag_jsonschema Tool.Changes { schema = identified_jsonschema; of_json = identified_of_json } flag_to_json
      (fun ({ id; version } : identified) -> changed id version (fun flag -> Ok { flag with active = `Inactive }));
    Tool.typed ~name:"feature-flag-set-release-condition-rollout" ~about:"Set what percentage of one release condition's audience a feature flag is served to."
      ~answer:flag_jsonschema Tool.Changes { schema = change_rollout_jsonschema; of_json = change_rollout_of_json } flag_to_json
      (fun ({ id; version; rollout_percentage = Derived.Number.Number percent; _ } : change_rollout) ->
        if percent < 0 || percent > 100 then Error (failure "out_of_range" (Tool.Numbered percent) "rollout_percentage must be between 0 and 100")
        else changed id version (fun flag -> Ok { flag with rollout = percent }));
  ]

let servers (world : World.t) = [ ("posthog", fun () -> tools world.posthog) ]
