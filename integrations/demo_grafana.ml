open Jsonkit.Primitives

module Wire = struct
  type dashboard_row = {
    uid : string;
    title : string;
    url : string;
    type_ : string; [@key "type"]
    folder_uid : string; [@key "folderUid"]
    folder_title : string; [@key "folderTitle"]
    folder_path : string; [@key "folderPath"]
    tags : Derived.Foreign.t;
    description : string;
  }
  [@@deriving to_json]

  type dashboard_meta = {
    folder_uid : string; [@key "folderUid"]
    folder_title : string; [@key "folderTitle"]
    slug : string;
    url : string;
    type_ : string; [@key "type"]
    version : int;
  }
  [@@deriving to_json]

  type silence_state = {
    state : string;
  }
  [@@deriving to_json]

  type matcher = {
    name : string;
    value : string;
    is_regex : bool; [@key "isRegex"]
    is_equal : bool; [@key "isEqual"]
  }
  [@@deriving to_json]

  type datasources = {
    datasources : Derived.Foreign.t;
    total : int;
    has_more : bool; [@key "hasMore"]
  }
  [@@deriving to_json]

  type datasource = {
    id : int;
    uid : string;
    name : string;
    type_ : string; [@key "type"]
    is_default : bool; [@key "isDefault"]
  }
  [@@deriving to_json]

  type dashboards = {
    dashboards : Derived.Foreign.t;
    total : int;
    has_more : bool; [@key "hasMore"]
  }
  [@@deriving to_json]

  type dashboard_link = {
    uid : string;
    title : string;
    url : string;
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type time_range = {
    from_ : string; [@key "from"]
    to_ : string; [@key "to"]
  }
  [@@deriving to_json]

  type field_defaults = {
    unit : string;
  }
  [@@deriving to_json]

  type panel_target = {
    ref_id : string; [@key "refId"]
    expr : string;
    datasource : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type panel_summary = {
    id : int;
    title : string;
    type_ : string; [@key "type"]
    query_count : int; [@key "queryCount"]
  }
  [@@deriving to_json]

  type panel_query = {
    title : string;
    query : string;
    datasource : Derived.Foreign.t;
    ref_id : string; [@key "refId"]
  }
  [@@deriving to_json]

  type instant_response = {
    data : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type instant_series = {
    metric : Derived.Foreign.t;
    value : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type range_response = {
    data : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type range_series = {
    metric : Derived.Foreign.t;
    values : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type rules = {
    rules : Derived.Foreign.t;
    truncated : bool;
  }
  [@@deriving to_json]

  type expression = {
    expr : string;
  }
  [@@deriving to_json]

  type silence_created = {
    silence_id : string; [@key "silenceID"]
  }
  [@@deriving to_json]

  type silence_removed = {
    status : string;
    silence_id : string;
  }
  [@@deriving to_json]

  type silence = {
    id : string;
    status : silence_state;
    updated_at : string; [@key "updatedAt"]
    comment : string;
    created_by : string; [@key "createdBy"]
    starts_at : string; [@key "startsAt"]
    ends_at : string; [@key "endsAt"]
    matchers : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type dashboard = {
    uid : string;
    title : string;
    description : string;
    tags : Derived.Foreign.t;
    time : time_range;
    refresh : string;
    panels : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type field_config = {
    defaults : field_defaults;
  }
  [@@deriving to_json]

  type dashboard_summary = {
    uid : string;
    title : string;
    description : string;
    tags : Derived.Foreign.t;
    panel_count : int; [@key "panelCount"]
    panels : Derived.Foreign.t;
    time_range : time_range; [@key "timeRange"]
    refresh : string;
    meta : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type rule_query = {
    ref_id : string; [@key "refId"]
    datasource_uid : string; [@key "datasourceUid"]
    model : expression;
  }
  [@@deriving to_json]

  type dashboard_full = {
    dashboard : dashboard;
    meta : Derived.Foreign.t;
    is_v2 : bool; [@key "isV2"]
  }
  [@@deriving to_json]

  type panel = {
    id : int;
    title : string;
    type_ : string; [@key "type"]
    datasource : Derived.Foreign.t;
    field_config : field_config; [@key "fieldConfig"]
    targets : Derived.Foreign.t;
  }
  [@@deriving to_json]
  type source = { uid : string; kind : string [@key "type"] } [@@deriving to_json]

  type rule = {
    uid : string;
    title : string;
    state : string;
    health : string;
    folder_uid : string;
    rule_group : string;
    wait : string; [@key "for"]
    last_evaluation : string;
    labels : string Derived.Keyed.t;
    annotations : string Derived.Keyed.t;
    condition : string option; [@option] [@drop_default]
    is_paused : bool option; [@option] [@drop_default]
    data : rule_query list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type panel = { panel_id : int option [@key "panelId"] [@option] } [@@deriving of_json]
    type matcher = { name : string option; [@option] value : string option [@option] } [@@deriving of_json]
    type silence = { matchers : matcher list option [@option] } [@@deriving of_json]
  end

end

(** Grafana's MCP server (grafana/mcp-grafana) over a demo world: its tool names, arguments and answers. *)

(** A silence the person put on alerts. *)
type silence = { id : string; matchers : (string * string) list; starts : string; ends : string; comment : string; author : string; standing : [ `Active | `Expired ] }

let tools (world : World.Grafana.t) =
  let open World.Grafana in
  let fallback, others = world.series in
  let lower = String.lowercase_ascii in
  let mentions text word =
    let text = lower text and word = lower word in
    let n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    n = 0 || at 0
  in
  let series_of expr =
    let all = fallback :: others in
    Option.value ~default:fallback
      (match List.find_opt (fun (series : series) -> series.expr = String.trim expr) all with
      | Some exact -> Some exact
      | None -> List.find_opt (fun (series : series) -> mentions expr series.metric || List.exists (mentions expr) series.words) all)
  in
  let folder_title uid = Option.value ~default:uid (List.assoc_opt uid world.folders) in
  let strings arguments key =
    match By_fields.text arguments key with
    | Some one -> [ one ]
    | None -> Option.value ~default:[] (By_fields.string_list arguments key)
  in
  let page arguments ~default items =
    let limit = max 1 (min 100 (By_fields.number arguments "limit" ~default)) and page = max 1 (By_fields.number arguments "page" ~default:1) in
    (List.filteri (fun i _ -> i >= (page - 1) * limit && i < page * limit) items, List.length items > page * limit)
  in
  let hit (dashboard : dashboard) =
    (Wire.dashboard_row_to_json {
        uid = dashboard.uid;
        title = dashboard.title;
        url = ("/d/" ^ dashboard.uid);
        type_ = "dash-db";
        folder_uid = dashboard.folder;
        folder_title = (folder_title dashboard.folder);
        folder_path = (folder_title dashboard.folder);
        tags = Derived.Foreign.taken (`List (List.map (fun tag -> `String tag) dashboard.tags));
        description = dashboard.about;
      } :> Yojson.Safe.t)
  in
  let found arguments k =
    Result.bind (By_fields.given arguments "uid") (fun uid ->
        Option.fold ~none:(Error (Tool.unknown "dashboard" (`Named uid))) ~some:k (List.find_opt (fun (dashboard : dashboard) -> dashboard.uid = uid) world.dashboards))
  in
  let default_source = List.nth_opt world.datasources 0 in
  let source_json =
    (Option.fold
       ~none:(Derived.Empty.to_json Derived.Empty.Empty)
       ~some:(fun (source : datasource) -> Wire.source_to_json { uid = source.uid; kind = source.kind })
       default_source :> Yojson.Safe.t)
  in
  let drawing_name = function Timeseries -> "timeseries" | Stat -> "stat" in
  let meta (dashboard : dashboard) =
    (Wire.dashboard_meta_to_json {
        folder_uid = dashboard.folder;
        folder_title = (folder_title dashboard.folder);
        slug = dashboard.uid;
        url = ("/d/" ^ dashboard.uid);
        type_ = "db";
        version = 1;
      } :> Yojson.Safe.t)
  in
  let silences : (string, silence) Hashtbl.t = Hashtbl.create 4 in
  let silence_json (silence : silence) =
    (Wire.silence_to_json {
        id = silence.id;
        status = {
          state = (match silence.standing with `Active -> "active" | `Expired -> "expired");
        };
        updated_at = silence.starts;
        comment = silence.comment;
        created_by = silence.author;
        starts_at = silence.starts;
        ends_at = silence.ends;
        matchers = Derived.Foreign.taken (`List
            (List.map
               (fun (name, value) -> (Wire.matcher_to_json {
                   name = name;
                   value = value;
                   is_regex = false;
                   is_equal = true;
                 } :> Yojson.Safe.t))
               silence.matchers));
      } :> Yojson.Safe.t)
  in
  let state_name = function Firing -> "firing" | Pending -> "pending" | Normal -> "normal" in
  let pairs items = (Derived.Keyed.to_json string_to_json (Keyed items) :> Yojson.Safe.t) in
  let evaluated () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:00Z" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min
  in
  let rule_fields (rule : rule) : Wire.rule =
    { uid = rule.uid; title = rule.title; state = state_name rule.state; health = "ok"; folder_uid = rule.folder;
      rule_group = rule.group; wait = rule.wait; last_evaluation = evaluated (); labels = Keyed rule.labels;
      annotations = Keyed [ ("summary", rule.summary) ]; condition = None; is_paused = None; data = None }
  in
  [
    {
      By_fields.name = "list_datasources";
      about = "Datasources, optionally of one type.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "type" `String "e.g. prometheus, loki.";
          By_fields.optional "name" `String "Part of the name.";
          By_fields.optional "limit" `Integer "Default 50.";
          By_fields.optional "offset" `Integer "Default 0.";
        ];
      run =
        (fun arguments ->
          let kept =
            List.filter
              (fun (source : datasource) ->
                Option.fold ~none:true ~some:(fun kind -> kind = source.kind) (By_fields.text arguments "type")
                && mentions source.name (Option.value ~default:"" (By_fields.text arguments "name")))
              world.datasources
          in
          Ok
            (Wire.datasources_to_json {
                datasources = Derived.Foreign.taken (`List
                     (List.map
                        (fun (source : datasource) ->
                          (Wire.datasource_to_json {
                              id = (1 + Option.value ~default:0 (List.find_index (fun known -> known = source) world.datasources));
                              uid = source.uid;
                              name = source.name;
                              type_ = source.kind;
                              is_default = (Some source = default_source);
                            } :> Yojson.Safe.t))
                        kept));
                total = (List.length kept);
                has_more = false;
              } :> Yojson.Safe.t));
    };
    {
      name = "search_dashboards";
      about = "Search dashboards by title, folder, tag or star.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "query" `String "Part of the title.";
          By_fields.optional "folderUid" `String "Only this folder.";
          By_fields.optional "folderPath" `String "Only this folder path, e.g. Ops/Production.";
          By_fields.optional "tag" `Strings "All of these tags.";
          By_fields.optional "starred" `Boolean "Only starred dashboards.";
          By_fields.optional "limit" `Integer "Default 50, at most 100.";
          By_fields.optional "page" `Integer "From 1.";
        ];
      run =
        (fun arguments ->
          let tags = strings arguments "tag" in
          let kept =
            List.filter
              (fun (dashboard : dashboard) ->
                mentions dashboard.title (Option.value ~default:"" (By_fields.text arguments "query"))
                && Option.fold ~none:true ~some:(fun uid -> uid = dashboard.folder) (By_fields.text arguments "folderUid")
                && Option.fold ~none:true ~some:(fun path -> lower path = lower (folder_title dashboard.folder)) (By_fields.text arguments "folderPath")
                && List.for_all (fun tag -> List.mem tag dashboard.tags) tags
                && By_fields.flag arguments "starred" ~set:(dashboard.pin = Starred) ~unset:true)
              world.dashboards
          in
          let shown, more = page arguments ~default:50 kept in
          Ok (Wire.dashboards_to_json {
              dashboards = Derived.Foreign.taken (`List (List.map hit shown));
              total = (List.length shown);
              has_more = more;
            } :> Yojson.Safe.t));
    };
    {
      name = "search_folders";
      about = "Search folders by title.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Part of the title." ];
      run =
        (fun arguments ->
          let kept = List.filter (fun (_, title) -> mentions title (Option.value ~default:"" (By_fields.text arguments "query"))) world.folders in
          Ok
            (Wire.dashboards_to_json {
                dashboards = Derived.Foreign.taken (`List
                     (List.map
                        (fun (uid, title) -> (Wire.dashboard_link_to_json {
                            uid = uid;
                            title = title;
                            url = ("/dashboards/f/" ^ uid);
                            type_ = "dash-folder";
                          } :> Yojson.Safe.t))
                        kept));
                total = (List.length kept);
                has_more = false;
              } :> Yojson.Safe.t));
    };
    {
      name = "get_dashboard_by_uid";
      about = "The whole dashboard JSON with its metadata.";
      access = Tool.Reads;
      fields = [ By_fields.required "uid" `String "The dashboard uid."; By_fields.optional "version" `Integer "A saved version." ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              Ok
                (Wire.dashboard_full_to_json {
                    dashboard = {
                      uid = dashboard.uid;
                      title = dashboard.title;
                      description = dashboard.about;
                      tags = Derived.Foreign.taken (`List (List.map (fun tag -> `String tag) dashboard.tags));
                      time = {
                        from_ = "now-2h";
                        to_ = "now";
                      };
                      refresh = "30s";
                      panels = Derived.Foreign.taken (`List
                               (List.mapi
                                  (fun i (panel : panel) ->
                                    (Wire.panel_to_json {
                                        id = (i + 1);
                                        title = panel.title;
                                        type_ = (drawing_name panel.drawing);
                                        datasource = Derived.Foreign.taken (source_json);
                                        field_config = {
                                          defaults = {
                                            unit = panel.unit;
                                          };
                                        };
                                        targets = Derived.Foreign.taken (`List [ (Wire.panel_target_to_json {
                                            ref_id = "A";
                                            expr = panel.expr;
                                            datasource = Derived.Foreign.taken (source_json);
                                          } :> Yojson.Safe.t) ]);
                                      } :> Yojson.Safe.t))
                                  dashboard.panels));
                    };
                    meta = Derived.Foreign.taken (meta dashboard);
                    is_v2 = false;
                  } :> Yojson.Safe.t)));
    };
    {
      name = "get_dashboard_summary";
      about = "A compact overview of a dashboard: its panels, variables and time range.";
      access = Tool.Reads;
      fields = [ By_fields.required "uid" `String "The dashboard uid." ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              Ok
                (Wire.dashboard_summary_to_json {
                    uid = dashboard.uid;
                    title = dashboard.title;
                    description = dashboard.about;
                    tags = Derived.Foreign.taken (`List (List.map (fun tag -> `String tag) dashboard.tags));
                    panel_count = (List.length dashboard.panels);
                    panels = Derived.Foreign.taken (`List
                         (List.mapi
                            (fun i (panel : panel) ->
                              (Wire.panel_summary_to_json {
                                  id = (i + 1);
                                  title = panel.title;
                                  type_ = (drawing_name panel.drawing);
                                  query_count = 1;
                                } :> Yojson.Safe.t))
                            dashboard.panels));
                    time_range = {
                      from_ = "now-2h";
                      to_ = "now";
                    };
                    refresh = "30s";
                    meta = Derived.Foreign.taken (meta dashboard);
                  } :> Yojson.Safe.t)));
    };
    {
      name = "get_dashboard_panel_queries";
      about = "The queries of a dashboard's panels with their datasource.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "uid" `String "The dashboard uid.";
          By_fields.optional "panelId" `Integer "Only this panel.";
          By_fields.optional "variables" `Object "Values for the dashboard's variables.";
          By_fields.optional "start" `String "Default now-1h.";
          By_fields.optional "end" `String "Default now.";
        ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              let only = Option.bind (Result.to_option (Derived.read Wire.Read.panel_of_json arguments)) (fun panel -> panel.panel_id) in
              Ok
                (`List
                   (List.concat
                      (List.mapi
                         (fun i (panel : panel) ->
                           if Option.fold ~none:true ~some:(fun id -> id = i + 1) only then
                             [ (Wire.panel_query_to_json {
                                 title = panel.title;
                                 query = panel.expr;
                                 datasource = Derived.Foreign.taken (source_json);
                                 ref_id = "A";
                               } :> Yojson.Safe.t) ]
                           else [])
                         dashboard.panels)))));
    };
    {
      name = "query_prometheus";
      about = "Run a PromQL query, as a range by default or as an instant.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "datasourceUid" `String "The Prometheus datasource uid.";
          By_fields.required "expr" `String "The PromQL expression.";
          By_fields.optional "startTime" `String "RFC3339 or relative such as now-2h; needed for a range.";
          By_fields.required "endTime" `String "RFC3339 or relative such as now.";
          By_fields.optional "stepSeconds" `Integer "The step of a range.";
          By_fields.optional "queryType" `String "range (the default) or instant.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "datasourceUid") (fun uid ->
              Result.bind (By_fields.given arguments "expr") (fun expr ->
                  Result.bind (By_fields.given arguments "endTime") (fun _ ->
                      if not (List.exists (fun (source : datasource) -> source.uid = uid) world.datasources) then Error (Tool.unknown "datasource" (`Named uid))
                      else
                        let series = series_of expr and start = Demo_sentry.seconds world.start in
                        let metric = pairs (("__name__", series.metric) :: series.labels) in
                        let point i value = `List [ `Int (start + (i * 600)); `String (Printf.sprintf "%g" value) ] in
                        match Option.value ~default:"range" (By_fields.text arguments "queryType") with
                        | "instant" ->
                            let last = List.length series.values - 1 in
                            Ok (Wire.instant_response_to_json {
                                data = Derived.Foreign.taken (`List [ (Wire.instant_series_to_json {
                                metric = Derived.Foreign.taken (metric);
                                value = Derived.Foreign.taken (point last (List.nth series.values last));
                              } :> Yojson.Safe.t) ]);
                              } :> Yojson.Safe.t)
                        | "range" ->
                            Result.map
                              (fun _ -> (Wire.range_response_to_json {
                                  data = Derived.Foreign.taken (`List [ (Wire.range_series_to_json {
                                  metric = Derived.Foreign.taken (metric);
                                  values = Derived.Foreign.taken (`List (List.mapi point series.values));
                                } :> Yojson.Safe.t) ]);
                                } :> Yojson.Safe.t))
                              (By_fields.given arguments "startTime")
                        | other -> Error { Tool.code = "invalid_query_type"; id = Tool.Named other; text = "invalid query type: " ^ other }))));
    };
    {
      name = "list_prometheus_metric_names";
      about = "Metric names of a Prometheus datasource.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "datasourceUid" `String "The Prometheus datasource uid.";
          By_fields.optional "regex" `String "Part of the name.";
          By_fields.optional "limit" `Integer "Default 10.";
          By_fields.optional "page" `Integer "From 1.";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              let names =
                List.sort_uniq compare
                  (List.filter_map
                     (fun (series : series) -> if mentions series.metric (Option.value ~default:"" (By_fields.text arguments "regex")) then Some series.metric else None)
                     (fallback :: others))
              in
              `List (List.map (fun name -> `String name) (fst (page arguments ~default:10 names))))
            (By_fields.given arguments "datasourceUid"));
    };
    {
      name = "alerting_rules_read";
      about = "List alert rules with their state, or get one by uid.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "operation" (`Choice [ "list"; "get"; "versions" ]) "What to read.";
          By_fields.optional "rule_uid" `String "For get.";
          By_fields.optional "folder_uid" `String "Only this folder.";
          By_fields.optional "rule_group" `String "Only this group.";
          By_fields.optional "search_rule_name" `String "Part of the title.";
          By_fields.optional "states" `Strings "firing, pending, normal.";
          By_fields.optional "rule_limit" `Integer "Default 200.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "operation") (function
            | "list" ->
                let states = strings arguments "states" in
                Ok
                  (Wire.rules_to_json {
                      rules = Derived.Foreign.taken (`List
                           (List.filter_map
                              (fun (rule : rule) ->
                                if
                                  (states = [] || List.mem (state_name rule.state) states)
                                  && mentions rule.title (Option.value ~default:"" (By_fields.text arguments "search_rule_name"))
                                  && Option.fold ~none:true ~some:(fun uid -> uid = rule.folder) (By_fields.text arguments "folder_uid")
                                  && Option.fold ~none:true ~some:(fun group -> group = rule.group) (By_fields.text arguments "rule_group")
                                then Some (Wire.rule_to_json (rule_fields rule) :> Yojson.Safe.t)
                                else None)
                              world.rules));
                      truncated = false;
                    } :> Yojson.Safe.t)
            | "get" ->
                Result.bind (By_fields.given arguments "rule_uid") (fun uid ->
                    Option.fold
                      ~none:(Error (Tool.unknown "rule" (`Named uid)))
                      ~some:(fun (rule : rule) ->
                        Ok
                          (Wire.rule_to_json
                             { (rule_fields rule) with condition = Some "A"; is_paused = Some false;
                               data = Some [ { ref_id = "A"; datasource_uid = Option.fold ~none:"" ~some:(fun (source : datasource) -> source.uid) default_source;
                                               model = { expr = rule.expr } } ] }
                            :> Yojson.Safe.t))
                      (List.find_opt (fun (rule : rule) -> rule.uid = uid) world.rules))
            | other -> Error { Tool.code = "unsupported_operation"; id = Tool.Named other; text = "unsupported operation " ^ other }));
    };
    {
      name = "alerting_silences_read";
      about = "List silences, or get one by id.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "operation" (`Choice [ "list"; "get" ]) "What to read.";
          By_fields.optional "silence_id" `String "For get.";
          By_fields.optional "rule_uid" `String "Only silences of this alert rule.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "operation") (function
            | "list" ->
                let all = List.sort (fun (a : silence) b -> compare a.id b.id) (List.of_seq (Hashtbl.to_seq_values silences)) in
                Ok
                  (`List
                     (List.filter_map
                        (fun (silence : silence) ->
                          if Option.fold ~none:true ~some:(fun uid -> List.mem ("__alert_rule_uid__", uid) silence.matchers) (By_fields.text arguments "rule_uid") then
                            Some (silence_json silence)
                          else None)
                        all))
            | "get" ->
                Result.bind (By_fields.given arguments "silence_id") (fun id ->
                    Option.to_result ~none:(Tool.unknown "silence" (`Named id)) (Option.map silence_json (Hashtbl.find_opt silences id)))
            | other -> Error { Tool.code = "unsupported_operation"; id = Tool.Named other; text = "unsupported operation " ^ other }));
    };
    {
      name = "alerting_silences_write";
      about = "Create, update or expire a silence; match __alert_rule_uid__ to mute one rule.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "operation" (`Choice [ "create"; "update"; "delete" ]) "What to do.";
          By_fields.optional "silence_id" `String "For update and delete.";
          By_fields.optional "matchers" `Objects "[{name, value, isRegex, isEqual}], at least one for create.";
          By_fields.optional "starts_at" `String "RFC3339.";
          By_fields.optional "ends_at" `String "RFC3339.";
          By_fields.optional "comment" `String "Why.";
          By_fields.optional "created_by" `String "Who.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "operation") (function
            | ("create" | "update") as operation ->
                let matchers =
                  match Derived.read Wire.Read.silence_of_json arguments with
                  | Ok { matchers = Some items } ->
                      List.filter_map
                        (fun (item : Wire.Read.matcher) -> Option.bind item.name (fun name -> Option.map (fun value -> (name, value)) item.value))
                        items
                  | _ -> []
                in
                Result.bind (By_fields.given arguments "starts_at") (fun starts ->
                    Result.bind (By_fields.given arguments "ends_at") (fun ends ->
                        Result.bind (By_fields.given arguments "comment") (fun comment ->
                            let id =
                              match operation with
                              | "update" -> By_fields.given arguments "silence_id"
                              | _ -> Ok (Printf.sprintf "silence-%03d" (Hashtbl.length silences + 1))
                            in
                            Result.bind id (fun id ->
                                if matchers = [] then Error { Tool.code = "missing_argument"; id = Tool.Named "matchers"; text = "Missing argument matchers" }
                                else begin
                                  Hashtbl.replace silences id
                                    { id; matchers; starts; ends; comment; author = Option.value ~default:"grafana-assistant" (By_fields.text arguments "created_by"); standing = `Active };
                                  Ok (Wire.silence_created_to_json {
                                      silence_id = id;
                                    } :> Yojson.Safe.t)
                                end))))
            | "delete" ->
                Result.bind (By_fields.given arguments "silence_id") (fun id ->
                    Option.fold
                      ~none:(Error (Tool.unknown "silence" (`Named id)))
                      ~some:(fun silence ->
                        Hashtbl.replace silences id { silence with standing = `Expired };
                        Ok (Wire.silence_removed_to_json {
                            status = "deleted";
                            silence_id = id;
                          } :> Yojson.Safe.t))
                      (Hashtbl.find_opt silences id))
            | other -> Error { Tool.code = "unsupported_operation"; id = Tool.Named other; text = "unsupported operation " ^ other }));
    };
    {
      name = "generate_deeplink";
      about = "A URL to a dashboard, a panel or Explore in Grafana.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "resourceType" `String "dashboard, panel or explore.";
          By_fields.optional "dashboardUid" `String "For dashboard and panel.";
          By_fields.optional "datasourceUid" `String "For explore.";
          By_fields.optional "panelId" `Integer "For panel.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "resourceType") (fun kind ->
              let dashboard = By_fields.given arguments "dashboardUid" in
              match lower kind with
              | "dashboard" -> Result.map (fun uid -> `String (world.site ^ "/d/" ^ uid)) dashboard
              | "panel" ->
                  Result.bind dashboard (fun uid ->
                      Result.map (fun panel -> `String (Printf.sprintf "%s/d/%s?viewPanel=%d" world.site uid panel)) (By_fields.given_number arguments "panelId"))
              | "explore" -> Result.map (fun uid -> `String (world.site ^ "/explore?left=" ^ uid)) (By_fields.given arguments "datasourceUid")
              | other -> Error { Tool.code = "unsupported_resource"; id = Tool.Named other; text = "unsupported resource type " ^ other }));
    };
  ]
