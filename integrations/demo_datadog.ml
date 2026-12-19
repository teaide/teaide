open Jsonkit.Primitives

(** Datadog's hosted MCP server (mcp.datadoghq.com) over a demo world: its tool names and arguments; Datadog publishes no answer formats, so the answers are ours. *)

(** A monitor the person created through the server: always a draft, as Datadog makes them. *)
type draft = { id : int; name : string; kind : string; query : string; message : string; tags : string list }

type monitor = {
  id : int;
  name : string;
  kind : string; [@key "type"]
  status : string;
  query : string;
  message : string;
  priority : int;
  tags : string list;
  muted : bool;
  draft : bool;
  last_triggered : string option;
  url : string;
}
[@@deriving to_json, jsonschema]

type monitors = { monitors : monitor list; total : int } [@@deriving to_json, jsonschema]
type point = { time : string; value : float } [@@deriving to_json, jsonschema]
type series = { query : string; expression : string; metric : string; unit : string; points : point list } [@@deriving to_json, jsonschema]

type metric_reply = {
  query : string;
  expression : string;
  metric : string;
  unit : string;
  points : point list;
  more : series list;
  url : string;
}
[@@deriving to_json, jsonschema]

type metric_name = { name : string; unit : string } [@@deriving to_json, jsonschema]
type metrics = { metrics : metric_name list } [@@deriving to_json, jsonschema]
type log_line = { timestamp : string; service : string; status : string; host : string; message : string } [@@deriving to_json, jsonschema]
type logs = { logs : log_line list; total : int; url : string } [@@deriving to_json, jsonschema]
type grouped_logs = { columns : string list; rows : (string * int) list } [@@deriving to_json, jsonschema]
type dashboard = { id : string; title : string; description : string; author : string; modified_at : string; url : string } [@@deriving to_json, jsonschema]
type dashboards = { dashboards : dashboard list } [@@deriving to_json, jsonschema]
type source = { data_source : string; name : string; query : string } [@@deriving to_json, jsonschema]
type request = { queries : source list } [@@deriving to_json, jsonschema]
type definition = { kind : string [@key "type"]; title : string; requests : request list } [@@deriving to_json, jsonschema]
type widget = { id : int; definition : definition } [@@deriving to_json, jsonschema]
type dashboard_detail = { id : string; title : string; description : string; author : string; url : string; widgets : widget list } [@@deriving to_json, jsonschema]

type find_monitors = {
  query : string option; [@option] [@description "Monitor search syntax."]
  sort : string option; [@option] [@description "A field such as name or status."]
  include_tags : bool option; [@option] [@description "Also the tags."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type create_monitor = {
  name : string; [@description "The monitor's name."]
  kind : string; [@key "type"] [@description "metric alert, log alert, query alert…"]
  query : string; [@description "The monitor query."]
  message : string option; [@option] [@description "What the notification says."]
  tags : string list option; [@option] [@description "Tags such as service:api."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type get_metric = {
  queries : Derived.Texts.t; [@description "Metric queries such as avg:system.cpu.user{env:prod} by {host}."]
  formulas : string list option; [@option] [@description "Expressions over the queries."]
  from : string option; [@option] [@description "Relative such as now-1h, or ISO 8601."]
  until : string option; [@key "to"] [@option] [@description "Relative such as now, or ISO 8601."]
  interval : int option; [@option] [@description "The step."]
  raw_data : bool option; [@option] [@description "Raw points instead of binned ones."]
  response_format : string option; [@option] [@description "How to answer."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type find_metrics = {
  name_filter : string option; [@option] [@description "Part of the name."]
  tag_filter : string option; [@option] [@description "Tags the metric carries."]
  from : string option; [@option] [@description "Active since."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type find_logs = {
  query : string option; [@option] [@description "Log search syntax."]
  from : string option; [@option] [@description "Relative such as now-1h, or ISO 8601."]
  until : string option; [@key "to"] [@option] [@description "Relative such as now, or ISO 8601."]
  sort : string option; [@option] [@description "-timestamp (newest first, the default) or timestamp."]
  indexes : string list option; [@option] [@description "Index names."]
  extra_fields : string list option; [@option] [@description "More attributes to return."]
  use_log_patterns : bool option; [@option] [@description "Cluster the logs into patterns."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type analyze_logs = {
  sql_query : string; [@description "SQL over the logs table."]
  filter : string option; [@option] [@description "Log search syntax applied first."]
  from : string option; [@option] [@description "Relative such as now-1h, or ISO 8601."]
  until : string option; [@key "to"] [@option] [@description "Relative such as now, or ISO 8601."]
  indexes : string list option; [@option] [@description "Index names."]
  extra_columns : string list option; [@option] [@description "More attributes as columns."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type find_dashboards = {
  query : string option; [@option] [@description "Part of the title."]
  sort : string option; [@option] [@description "A field such as title or modified."]
  include_description : bool option; [@option] [@description "Also the description."]
  max_queries_per_dashboard : int option; [@option] [@description "How many widget queries to list."]
  start_at : int option; [@option] [@description "Where to continue a long answer."]
  max_tokens : int option; [@option] [@description "How much to answer."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

type get_dashboard = {
  dashboard_id : string; [@description "The dashboard id."]
  include_widgets : bool option; [@option] [@description "Also the widgets."]
  telemetry : Derived.Foreign.t option; [@option] [@description "Why the call is made."]
}
[@@deriving of_json, jsonschema]

let tools (world : World.Datadog.t) =
  let fallback, others = world.metrics in
  let lower = String.lowercase_ascii in
  let mentions text word =
    let text = lower text and word = lower word in
    let n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    n = 0 || at 0
  in
  let terms query =
    List.filter_map
      (fun word ->
        let word = String.concat "" (String.split_on_char '"' word) in
        if word = "" || lower word = "and" then None
        else
          match String.index_opt word ':' with
          | Some at when at > 0 -> Some (`Facet (lower (String.sub word 0 at), lower (String.sub word (at + 1) (String.length word - at - 1))))
          | _ -> Some (`Text word))
      (String.split_on_char ' ' query)
  in
  let state_name = function World.Datadog.Alert -> "Alert" | Warn -> "Warn" | Ok -> "OK" | No_data -> "No Data" in
  let drafts : draft list ref = ref [] in
  let url id = Printf.sprintf "%s/monitors/%d" world.site id in
  let monitor_json (monitor : World.Datadog.monitor) : monitor =
    {
      id = monitor.id; name = monitor.name; kind = monitor.kind; status = state_name monitor.state;
      query = monitor.query; message = monitor.message; priority = monitor.priority;
      tags = [ "service:" ^ monitor.service; "env:prod" ]; muted = (monitor.sound = Muted); draft = false;
      last_triggered = monitor.triggered; url = url monitor.id;
    }
  in
  let draft_json (draft : draft) : monitor =
    {
      id = draft.id; name = draft.name; kind = draft.kind; status = "No Data";
      query = draft.query; message = draft.message; priority = 5; tags = draft.tags;
      muted = false; draft = true; last_triggered = None; url = url draft.id;
    }
  in
  let series_of query =
    let all = fallback :: others in
    Option.value ~default:fallback
      (match List.find_opt (fun (metric : World.Datadog.metric) -> metric.query = String.trim query) all with
      | Some exact -> Some exact
      | None -> List.find_opt (fun (metric : World.Datadog.metric) -> mentions query metric.name || List.exists (mentions query) metric.words) all)
  in
  let start = Demo_sentry.seconds world.start in
  let logs_matching query =
    List.filter
      (fun (log : World.Datadog.log) ->
        List.for_all
          (function
            | `Facet ("service", wanted) -> lower log.service = wanted
            | `Facet ("status", wanted) -> lower log.status = wanted
            | `Facet ("host", wanted) -> lower log.host = wanted
            | `Facet _ -> true
            | `Text word -> word = "*" || mentions log.message word)
          (terms query))
      world.logs
  in
  [
    Tool.typed ~name:"search_datadog_monitors"
      ~about:"Monitors with their status, query and tags; filter with monitor search syntax such as status:alert muted:false service:api priority:p1."
      ~answer:monitors_jsonschema Tool.Reads { schema = find_monitors_jsonschema; of_json = find_monitors_of_json } monitors_to_json
      (fun ({ query; _ } : find_monitors) ->
          let asked = terms (Option.value ~default:"" query) in
          let keeps name status service priority muted draft =
            List.for_all
              (function
                | `Facet ("status", wanted) -> lower status = wanted || lower (String.concat "" (String.split_on_char ' ' status)) = wanted
                | `Facet ("muted", wanted) -> string_of_bool muted = wanted
                | `Facet ("draft", wanted) -> string_of_bool draft = wanted
                | `Facet ("service", wanted) | `Facet ("tag", wanted) -> wanted = service || wanted = "service:" ^ service
                | `Facet ("priority", wanted) -> wanted = Printf.sprintf "p%d" priority
                | `Facet _ -> true
                | `Text word -> mentions name word)
              asked
          in
          let found =
            List.filter_map
              (fun (monitor : World.Datadog.monitor) ->
                if keeps monitor.name (state_name monitor.state) monitor.service monitor.priority (monitor.sound = Muted) false then Some (monitor_json monitor) else None)
              world.monitors
            @ List.filter_map (fun (draft : draft) -> if keeps draft.name "No Data" "" 5 false true then Some (draft_json draft) else None) !drafts
          in
          Ok { monitors = found; total = List.length found });
    Tool.typed ~name:"create_datadog_monitor"
      ~about:"Create a monitor as a draft: it notifies nobody and has priority 5 until it is published in Datadog."
      ~answer:monitor_jsonschema Tool.Changes { schema = create_monitor_jsonschema; of_json = create_monitor_of_json } monitor_to_json
      (fun ({ name; kind; query; message; tags; _ } : create_monitor) ->
        let draft = {
          id = 9000 + List.length !drafts + 1;
          name; kind; query; message = Option.value ~default:"" message; tags = Option.value ~default:[] tags;
        } in
        drafts := !drafts @ [ draft ];
        Ok (draft_json draft));
    Tool.typed ~name:"get_datadog_metric"
      ~about:"Query metric time series: the first query's series, and the series of the other queries under more."
      ~answer:metric_reply_jsonschema Tool.Reads { schema = get_metric_jsonschema; of_json = get_metric_of_json } metric_reply_to_json
      (fun ({ queries = Derived.Texts.Texts queries; _ } : get_metric) ->
        let answered query : series =
          let metric = series_of query in
          {
            query; expression = metric.query; metric = metric.name; unit = metric.unit;
            points = List.mapi (fun i value -> { time = Demo_sentry.iso (start + (i * 300)); value }) metric.values;
          }
        in
        match queries with
        | [] -> Error { Tool.code = "missing_argument"; id = Tool.Named "queries"; text = "Missing argument queries" }
        | first :: more ->
            let ({ query; expression; metric; unit; points } : series) = answered first in
            Ok { query; expression; metric; unit; points; more = List.map answered more; url = world.site ^ "/metric/explorer" });
    Tool.typed ~name:"search_datadog_metrics" ~about:"Metric names, filtered by a name pattern or tags."
      ~answer:metrics_jsonschema Tool.Reads { schema = find_metrics_jsonschema; of_json = find_metrics_of_json } metrics_to_json
      (fun ({ name_filter; _ } : find_metrics) ->
        let asked = String.concat "" (String.split_on_char '*' (Option.value ~default:"" name_filter)) in
        let metrics =
          List.filter_map
            (fun (metric : World.Datadog.metric) -> if mentions metric.name asked then Some { name = metric.name; unit = metric.unit } else None)
            (fallback :: others)
        in
        Ok { metrics });
    Tool.typed ~name:"search_datadog_logs" ~about:"Search logs with log search syntax such as service:api status:error P2022."
      ~answer:logs_jsonschema Tool.Reads { schema = find_logs_jsonschema; of_json = find_logs_of_json } logs_to_json
      (fun ({ query; sort; _ } : find_logs) ->
        let found = logs_matching (Option.value ~default:"" query) in
        let ordered = match sort with Some "timestamp" -> List.rev found | _ -> found in
        let logs =
          List.map
            (fun (log : World.Datadog.log) -> { timestamp = log.time; service = log.service; status = log.status; host = log.host; message = log.message })
            ordered
        in
        Ok { logs; total = List.length ordered; url = world.site ^ "/logs" });
    Tool.typed ~name:"analyze_datadog_logs" ~about:"Count and aggregate logs with SQL over the logs table, e.g. SELECT service, COUNT(*) FROM logs GROUP BY service."
      ~answer:grouped_logs_jsonschema Tool.Reads { schema = analyze_logs_jsonschema; of_json = analyze_logs_of_json } grouped_logs_to_json
      (fun ({ sql_query = sql; filter; _ } : analyze_logs) ->
        let grouped = List.find_opt (fun column -> mentions sql ("group by " ^ column)) [ "service"; "status"; "host" ] in
        Option.fold
          ~none:(Error { Tool.code = "unsupported_sql"; id = Tool.Named sql; text = "Only GROUP BY service, status or host is answered" })
          ~some:(fun column ->
            let value (log : World.Datadog.log) = match column with "service" -> log.service | "status" -> log.status | _ -> log.host in
            let counts =
              List.fold_left
                (fun counts log ->
                  let key = value log in
                  (key, 1 + Option.value ~default:0 (List.assoc_opt key counts)) :: List.remove_assoc key counts)
                [] (logs_matching (Option.value ~default:"" filter))
            in
            Ok { columns = [ column; "count" ]; rows = List.stable_sort (fun (_, a) (_, b) -> compare b a) (List.rev counts) })
          grouped);
    Tool.typed ~name:"search_datadog_dashboards" ~about:"Dashboards by title."
      ~answer:dashboards_jsonschema Tool.Reads { schema = find_dashboards_jsonschema; of_json = find_dashboards_of_json } dashboards_to_json
      (fun ({ query; _ } : find_dashboards) ->
        let asked = Option.value ~default:"" query in
        let dashboards =
          List.filter_map
            (fun (dashboard : World.Datadog.dashboard) ->
              if mentions dashboard.title asked then
                Some {
                  id = dashboard.id; title = dashboard.title; description = dashboard.about;
                  author = dashboard.author; modified_at = dashboard.modified; url = world.site ^ "/dashboard/" ^ dashboard.id;
                }
              else None)
            world.dashboards
        in
        Ok { dashboards });
    Tool.typed ~name:"get_datadog_dashboard" ~about:"One dashboard: its title, description and widgets with their queries."
      ~answer:dashboard_detail_jsonschema Tool.Reads { schema = get_dashboard_jsonschema; of_json = get_dashboard_of_json } dashboard_detail_to_json
      (fun ({ dashboard_id = id; _ } : get_dashboard) ->
        Option.fold
          ~none:(Error (Tool.unknown "dashboard" (`Named id)))
          ~some:(fun (dashboard : World.Datadog.dashboard) ->
            let widgets =
              List.mapi
                (fun i (tile : World.Datadog.tile) ->
                  { id = i + 1; definition = { kind = "timeseries"; title = tile.title; requests = [ { queries = [ { data_source = "metrics"; name = "a"; query = tile.query } ] } ] } })
                dashboard.tiles
            in
            Ok {
              id = dashboard.id; title = dashboard.title; description = dashboard.about; author = dashboard.author;
              url = world.site ^ "/dashboard/" ^ dashboard.id; widgets;
            })
          (List.find_opt (fun (dashboard : World.Datadog.dashboard) -> dashboard.id = id) world.dashboards));
  ]

let servers (world : World.t) = [ ("datadog", fun () -> tools world.datadog) ]
