(** Datadog's hosted MCP server (mcp.datadoghq.com) over a demo world: its tool names and arguments; Datadog publishes no answer formats, so the answers are ours. *)

(** A monitor the person created through the server: always a draft, as Datadog makes them. *)
type draft = { id : int; name : string; kind : string; query : string; message : string; tags : string list }

let tools (world : World.Datadog.t) =
  let open World.Datadog in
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
  let common = [ By_fields.optional "start_at" `Integer "Where to continue a long answer."; By_fields.optional "max_tokens" `Integer "How much to answer."; By_fields.optional "telemetry" `Object "Why the call is made." ] in
  let window = [ By_fields.optional "from" `String "Relative such as now-1h, or ISO 8601."; By_fields.optional "to" `String "Relative such as now, or ISO 8601." ] in
  let state_name = function Alert -> "Alert" | Warn -> "Warn" | Ok -> "OK" | No_data -> "No Data" in
  let drafts : draft list ref = ref [] in
  let monitor_json (monitor : monitor) =
    `Assoc
      [
        ("id", `Int monitor.id);
        ("name", `String monitor.name);
        ("type", `String monitor.kind);
        ("status", `String (state_name monitor.state));
        ("query", `String monitor.query);
        ("message", `String monitor.message);
        ("priority", `Int monitor.priority);
        ("tags", `List [ `String ("service:" ^ monitor.service); `String "env:prod" ]);
        ("muted", `Bool (monitor.sound = Muted));
        ("draft", `Bool false);
        ("last_triggered", Option.fold ~none:`Null ~some:(fun time -> `String time) monitor.triggered);
        ("url", `String (Printf.sprintf "%s/monitors/%d" world.site monitor.id));
      ]
  in
  let draft_json (draft : draft) =
    `Assoc
      [
        ("id", `Int draft.id);
        ("name", `String draft.name);
        ("type", `String draft.kind);
        ("status", `String "No Data");
        ("query", `String draft.query);
        ("message", `String draft.message);
        ("priority", `Int 5);
        ("tags", `List (List.map (fun tag -> `String tag) draft.tags));
        ("muted", `Bool false);
        ("draft", `Bool true);
        ("last_triggered", `Null);
        ("url", `String (Printf.sprintf "%s/monitors/%d" world.site draft.id));
      ]
  in
  let series_of query =
    let all = fallback :: others in
    Option.value ~default:fallback
      (match List.find_opt (fun (metric : metric) -> metric.query = String.trim query) all with
      | Some exact -> Some exact
      | None -> List.find_opt (fun (metric : metric) -> mentions query metric.name || List.exists (mentions query) metric.words) all)
  in
  let start = Demo_sentry.seconds world.start in
  let logs_matching query =
    List.filter
      (fun (log : log) ->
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
    {
      By_fields.name = "search_datadog_monitors";
      about = "Monitors with their status, query and tags; filter with monitor search syntax such as status:alert muted:false service:api priority:p1.";
      access = Tool.Reads;
      fields = [ By_fields.optional "query" `String "Monitor search syntax."; By_fields.optional "sort" `String "A field such as name or status."; By_fields.optional "include_tags" `Boolean "Also the tags." ] @ common;
      run =
        (fun arguments ->
          let asked = terms (Option.value ~default:"" (By_fields.text arguments "query")) in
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
              (fun (monitor : monitor) ->
                if keeps monitor.name (state_name monitor.state) monitor.service monitor.priority (monitor.sound = Muted) false then Some (monitor_json monitor) else None)
              world.monitors
            @ List.filter_map (fun (draft : draft) -> if keeps draft.name "No Data" "" 5 false true then Some (draft_json draft) else None) !drafts
          in
          Result.Ok (`Assoc [ ("monitors", `List found); ("total", `Int (List.length found)) ]));
    };
    {
      name = "create_datadog_monitor";
      about = "Create a monitor as a draft: it notifies nobody and has priority 5 until it is published in Datadog.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "name" `String "The monitor's name.";
          By_fields.required "type" `String "metric alert, log alert, query alert…";
          By_fields.required "query" `String "The monitor query.";
          By_fields.optional "message" `String "What the notification says.";
          By_fields.optional "tags" `Strings "Tags such as service:api.";
          By_fields.optional "telemetry" `Object "Why the call is made.";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "name") (fun name ->
              Result.bind (By_fields.given arguments "type") (fun kind ->
                  Result.map
                    (fun query ->
                      let draft =
                        {
                          id = 9000 + List.length !drafts + 1;
                          name;
                          kind;
                          query;
                          message = Option.value ~default:"" (By_fields.text arguments "message");
                          tags =
                            (match Yojson.Safe.Util.member "tags" arguments with
                            | `List tags -> List.filter_map Yojson.Safe.Util.to_string_option tags
                            | _ -> []);
                        }
                      in
                      drafts := !drafts @ [ draft ];
                      draft_json draft)
                    (By_fields.given arguments "query"))));
    };
    {
      name = "get_datadog_metric";
      about = "Query metric time series: the first query's series, and the series of the other queries under more.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "queries" `Strings "Metric queries such as avg:system.cpu.user{env:prod} by {host}.";
          By_fields.optional "formulas" `Strings "Expressions over the queries.";
        ]
        @ window
        @ [ By_fields.optional "interval" `Integer "The step."; By_fields.optional "raw_data" `Boolean "Raw points instead of binned ones."; By_fields.optional "response_format" `String "How to answer." ]
        @ common;
      run =
        (fun arguments ->
          let queries =
            match Yojson.Safe.Util.member "queries" arguments with
            | `List queries -> List.filter_map Yojson.Safe.Util.to_string_option queries
            | `String one -> [ one ]
            | _ -> []
          in
          let answered asked =
            let metric = series_of asked in
            [
              ("query", `String asked);
              ("expression", `String metric.query);
              ("metric", `String metric.name);
              ("unit", `String metric.unit);
              ("points", `List (List.mapi (fun i value -> `Assoc [ ("time", `String (Demo_sentry.iso (start + (i * 300)))); ("value", `Float value) ]) metric.values));
            ]
          in
          match queries with
          | [] -> Result.Error { Tool.code = "missing_argument"; id = `String "queries"; text = "Missing argument queries" }
          | first :: rest ->
              Result.Ok
                (`Assoc
                   (answered first
                   @ [ ("more", `List (List.map (fun asked -> `Assoc (answered asked)) rest)); ("url", `String (world.site ^ "/metric/explorer")) ])));
    };
    {
      name = "search_datadog_metrics";
      about = "Metric names, filtered by a name pattern or tags.";
      access = Tool.Reads;
      fields = [ By_fields.optional "name_filter" `String "Part of the name."; By_fields.optional "tag_filter" `String "Tags the metric carries."; By_fields.optional "from" `String "Active since." ] @ common;
      run =
        (fun arguments ->
          let asked = String.concat "" (String.split_on_char '*' (Option.value ~default:"" (By_fields.text arguments "name_filter"))) in
          Result.Ok
            (`Assoc
               [
                 ( "metrics",
                   `List
                     (List.filter_map
                        (fun (metric : metric) -> if mentions metric.name asked then Some (`Assoc [ ("name", `String metric.name); ("unit", `String metric.unit) ]) else None)
                        (fallback :: others)) );
               ]));
    };
    {
      name = "search_datadog_logs";
      about = "Search logs with log search syntax such as service:api status:error P2022.";
      access = Tool.Reads;
      fields =
        [ By_fields.optional "query" `String "Log search syntax." ]
        @ window
        @ [
            By_fields.optional "sort" `String "-timestamp (newest first, the default) or timestamp.";
            By_fields.optional "indexes" `Strings "Index names.";
            By_fields.optional "extra_fields" `Strings "More attributes to return.";
            By_fields.optional "use_log_patterns" `Boolean "Cluster the logs into patterns.";
          ]
        @ common;
      run =
        (fun arguments ->
          let found = logs_matching (Option.value ~default:"" (By_fields.text arguments "query")) in
          let ordered = match By_fields.text arguments "sort" with Some "timestamp" -> List.rev found | _ -> found in
          Result.Ok
            (`Assoc
               [
                 ( "logs",
                   `List
                     (List.map
                        (fun (log : log) ->
                          `Assoc
                            [
                              ("timestamp", `String log.time);
                              ("service", `String log.service);
                              ("status", `String log.status);
                              ("host", `String log.host);
                              ("message", `String log.message);
                            ])
                        ordered) );
                 ("total", `Int (List.length ordered));
                 ("url", `String (world.site ^ "/logs"));
               ]));
    };
    {
      name = "analyze_datadog_logs";
      about = "Count and aggregate logs with SQL over the logs table, e.g. SELECT service, COUNT(*) FROM logs GROUP BY service.";
      access = Tool.Reads;
      fields =
        [ By_fields.required "sql_query" `String "SQL over the logs table."; By_fields.optional "filter" `String "Log search syntax applied first." ]
        @ window
        @ [ By_fields.optional "indexes" `Strings "Index names."; By_fields.optional "extra_columns" `Strings "More attributes as columns." ]
        @ common;
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "sql_query") (fun sql ->
              let grouped =
                List.find_opt
                  (fun column -> mentions sql ("group by " ^ column))
                  [ "service"; "status"; "host" ]
              in
              Option.fold
                ~none:(Result.Error { Tool.code = "unsupported_sql"; id = `String sql; text = "Only GROUP BY service, status or host is answered" })
                ~some:(fun column ->
                  let value (log : log) = match column with "service" -> log.service | "status" -> log.status | _ -> log.host in
                  let counts =
                    List.fold_left
                      (fun counts log -> (value log, 1 + Option.value ~default:0 (List.assoc_opt (value log) counts)) :: List.remove_assoc (value log) counts)
                      []
                      (logs_matching (Option.value ~default:"" (By_fields.text arguments "filter")))
                  in
                  Result.Ok
                    (`Assoc
                       [
                         ("columns", `List [ `String column; `String "count" ]);
                         ( "rows",
                           `List
                             (List.map
                                (fun (name, count) -> `List [ `String name; `Int count ])
                                (List.stable_sort (fun (_, a) (_, b) -> compare b a) (List.rev counts))) );
                       ]))
                grouped));
    };
    {
      name = "search_datadog_dashboards";
      about = "Dashboards by title.";
      access = Tool.Reads;
      fields =
        [
          By_fields.optional "query" `String "Part of the title.";
          By_fields.optional "sort" `String "A field such as title or modified.";
          By_fields.optional "include_description" `Boolean "Also the description.";
          By_fields.optional "max_queries_per_dashboard" `Integer "How many widget queries to list.";
        ]
        @ common;
      run =
        (fun arguments ->
          Result.Ok
            (`Assoc
               [
                 ( "dashboards",
                   `List
                     (List.filter_map
                        (fun (dashboard : dashboard) ->
                          if mentions dashboard.title (Option.value ~default:"" (By_fields.text arguments "query")) then
                            Some
                              (`Assoc
                                [
                                  ("id", `String dashboard.id);
                                  ("title", `String dashboard.title);
                                  ("description", `String dashboard.about);
                                  ("author", `String dashboard.author);
                                  ("modified_at", `String dashboard.modified);
                                  ("url", `String (world.site ^ "/dashboard/" ^ dashboard.id));
                                ])
                          else None)
                        world.dashboards) );
               ]));
    };
    {
      name = "get_datadog_dashboard";
      about = "One dashboard: its title, description and widgets with their queries.";
      access = Tool.Reads;
      fields = [ By_fields.required "dashboard_id" `String "The dashboard id."; By_fields.optional "include_widgets" `Boolean "Also the widgets."; By_fields.optional "telemetry" `Object "Why the call is made." ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "dashboard_id") (fun id ->
              Option.fold
                ~none:(Result.Error (Tool.unknown "dashboard" (`String id)))
                ~some:(fun (dashboard : dashboard) ->
                  Result.Ok
                    (`Assoc
                       [
                         ("id", `String dashboard.id);
                         ("title", `String dashboard.title);
                         ("description", `String dashboard.about);
                         ("author", `String dashboard.author);
                         ("url", `String (world.site ^ "/dashboard/" ^ dashboard.id));
                         ( "widgets",
                           `List
                             (List.mapi
                                (fun i (tile : tile) ->
                                  `Assoc
                                    [
                                      ("id", `Int (i + 1));
                                      ( "definition",
                                        `Assoc
                                          [
                                            ("type", `String "timeseries");
                                            ("title", `String tile.title);
                                            ("requests", `List [ `Assoc [ ("queries", `List [ `Assoc [ ("data_source", `String "metrics"); ("name", `String "a"); ("query", `String tile.query) ] ]) ] ]);
                                          ] );
                                    ])
                                dashboard.tiles) );
                       ]))
                (List.find_opt (fun (dashboard : dashboard) -> dashboard.id = id) world.dashboards)));
    };
  ]
