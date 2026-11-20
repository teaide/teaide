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
    match Yojson.Safe.Util.member key arguments with
    | `List items -> List.filter_map Yojson.Safe.Util.to_string_option items
    | `String one -> [ one ]
    | _ -> []
  in
  let page arguments ~default items =
    let limit = max 1 (min 100 (Tool.number arguments "limit" ~default)) and page = max 1 (Tool.number arguments "page" ~default:1) in
    (List.filteri (fun i _ -> i >= (page - 1) * limit && i < page * limit) items, List.length items > page * limit)
  in
  let hit (dashboard : dashboard) =
    `Assoc
      [
        ("uid", `String dashboard.uid);
        ("title", `String dashboard.title);
        ("url", `String ("/d/" ^ dashboard.uid));
        ("type", `String "dash-db");
        ("folderUid", `String dashboard.folder);
        ("folderTitle", `String (folder_title dashboard.folder));
        ("folderPath", `String (folder_title dashboard.folder));
        ("tags", `List (List.map (fun tag -> `String tag) dashboard.tags));
        ("description", `String dashboard.about);
      ]
  in
  let found arguments k =
    Result.bind (Tool.given arguments "uid") (fun uid ->
        Option.fold ~none:(Error (Tool.unknown "dashboard" (`String uid))) ~some:k (List.find_opt (fun (dashboard : dashboard) -> dashboard.uid = uid) world.dashboards))
  in
  let default_source = List.nth_opt world.datasources 0 in
  let source_json = `Assoc (Option.fold ~none:[] ~some:(fun (source : datasource) -> [ ("uid", `String source.uid); ("type", `String source.kind) ]) default_source) in
  let drawing_name = function Timeseries -> "timeseries" | Stat -> "stat" in
  let meta (dashboard : dashboard) =
    `Assoc
      [
        ("folderUid", `String dashboard.folder);
        ("folderTitle", `String (folder_title dashboard.folder));
        ("slug", `String dashboard.uid);
        ("url", `String ("/d/" ^ dashboard.uid));
        ("type", `String "db");
        ("version", `Int 1);
      ]
  in
  let silences : (string, silence) Hashtbl.t = Hashtbl.create 4 in
  let silence_json (silence : silence) =
    `Assoc
      [
        ("id", `String silence.id);
        ("status", `Assoc [ ("state", `String (match silence.standing with `Active -> "active" | `Expired -> "expired")) ]);
        ("updatedAt", `String silence.starts);
        ("comment", `String silence.comment);
        ("createdBy", `String silence.author);
        ("startsAt", `String silence.starts);
        ("endsAt", `String silence.ends);
        ( "matchers",
          `List
            (List.map
               (fun (name, value) -> `Assoc [ ("name", `String name); ("value", `String value); ("isRegex", `Bool false); ("isEqual", `Bool true) ])
               silence.matchers) );
      ]
  in
  let state_name = function Firing -> "firing" | Pending -> "pending" | Normal -> "normal" in
  let pairs items = `Assoc (List.map (fun (key, value) -> (key, `String value)) items) in
  let evaluated () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:00Z" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min
  in
  let rule_fields (rule : rule) =
    [
      ("uid", `String rule.uid);
      ("title", `String rule.title);
      ("state", `String (state_name rule.state));
      ("health", `String "ok");
      ("folder_uid", `String rule.folder);
      ("rule_group", `String rule.group);
      ("for", `String rule.wait);
      ("last_evaluation", `String (evaluated ()));
      ("labels", pairs rule.labels);
      ("annotations", pairs [ ("summary", rule.summary) ]);
    ]
  in
  [
    {
      Tool.name = "list_datasources";
      about = "Datasources, optionally of one type.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "type" `String "e.g. prometheus, loki.";
          Tool.optional "name" `String "Part of the name.";
          Tool.optional "limit" `Integer "Default 50.";
          Tool.optional "offset" `Integer "Default 0.";
        ];
      run =
        (fun arguments ->
          let kept =
            List.filter
              (fun (source : datasource) ->
                Option.fold ~none:true ~some:(fun kind -> kind = source.kind) (Tool.text arguments "type")
                && mentions source.name (Option.value ~default:"" (Tool.text arguments "name")))
              world.datasources
          in
          Ok
            (`Assoc
               [
                 ( "datasources",
                   `List
                     (List.map
                        (fun (source : datasource) ->
                          `Assoc
                            [
                              ("id", `Int (1 + Option.value ~default:0 (List.find_index (fun known -> known = source) world.datasources)));
                              ("uid", `String source.uid);
                              ("name", `String source.name);
                              ("type", `String source.kind);
                              ("isDefault", `Bool (Some source = default_source));
                            ])
                        kept) );
                 ("total", `Int (List.length kept));
                 ("hasMore", `Bool false);
               ]));
    };
    {
      name = "search_dashboards";
      about = "Search dashboards by title, folder, tag or star.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "query" `String "Part of the title.";
          Tool.optional "folderUid" `String "Only this folder.";
          Tool.optional "folderPath" `String "Only this folder path, e.g. Ops/Production.";
          Tool.optional "tag" `Strings "All of these tags.";
          Tool.optional "starred" `Boolean "Only starred dashboards.";
          Tool.optional "limit" `Integer "Default 50, at most 100.";
          Tool.optional "page" `Integer "From 1.";
        ];
      run =
        (fun arguments ->
          let tags = strings arguments "tag" in
          let kept =
            List.filter
              (fun (dashboard : dashboard) ->
                mentions dashboard.title (Option.value ~default:"" (Tool.text arguments "query"))
                && Option.fold ~none:true ~some:(fun uid -> uid = dashboard.folder) (Tool.text arguments "folderUid")
                && Option.fold ~none:true ~some:(fun path -> lower path = lower (folder_title dashboard.folder)) (Tool.text arguments "folderPath")
                && List.for_all (fun tag -> List.mem tag dashboard.tags) tags
                && Tool.flag arguments "starred" ~set:(dashboard.pin = Starred) ~unset:true)
              world.dashboards
          in
          let shown, more = page arguments ~default:50 kept in
          Ok (`Assoc [ ("dashboards", `List (List.map hit shown)); ("total", `Int (List.length shown)); ("hasMore", `Bool more) ]));
    };
    {
      name = "search_folders";
      about = "Search folders by title.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of the title." ];
      run =
        (fun arguments ->
          let kept = List.filter (fun (_, title) -> mentions title (Option.value ~default:"" (Tool.text arguments "query"))) world.folders in
          Ok
            (`Assoc
               [
                 ( "dashboards",
                   `List
                     (List.map
                        (fun (uid, title) -> `Assoc [ ("uid", `String uid); ("title", `String title); ("url", `String ("/dashboards/f/" ^ uid)); ("type", `String "dash-folder") ])
                        kept) );
                 ("total", `Int (List.length kept));
                 ("hasMore", `Bool false);
               ]));
    };
    {
      name = "get_dashboard_by_uid";
      about = "The whole dashboard JSON with its metadata.";
      access = Tool.Reads;
      fields = [ Tool.required "uid" `String "The dashboard uid."; Tool.optional "version" `Integer "A saved version." ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              Ok
                (`Assoc
                   [
                     ( "dashboard",
                       `Assoc
                         [
                           ("uid", `String dashboard.uid);
                           ("title", `String dashboard.title);
                           ("description", `String dashboard.about);
                           ("tags", `List (List.map (fun tag -> `String tag) dashboard.tags));
                           ("time", `Assoc [ ("from", `String "now-2h"); ("to", `String "now") ]);
                           ("refresh", `String "30s");
                           ( "panels",
                             `List
                               (List.mapi
                                  (fun i (panel : panel) ->
                                    `Assoc
                                      [
                                        ("id", `Int (i + 1));
                                        ("title", `String panel.title);
                                        ("type", `String (drawing_name panel.drawing));
                                        ("datasource", source_json);
                                        ("fieldConfig", `Assoc [ ("defaults", `Assoc [ ("unit", `String panel.unit) ]) ]);
                                        ("targets", `List [ `Assoc [ ("refId", `String "A"); ("expr", `String panel.expr); ("datasource", source_json) ] ]);
                                      ])
                                  dashboard.panels) );
                         ] );
                     ("meta", meta dashboard);
                     ("isV2", `Bool false);
                   ])));
    };
    {
      name = "get_dashboard_summary";
      about = "A compact overview of a dashboard: its panels, variables and time range.";
      access = Tool.Reads;
      fields = [ Tool.required "uid" `String "The dashboard uid." ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              Ok
                (`Assoc
                   [
                     ("uid", `String dashboard.uid);
                     ("title", `String dashboard.title);
                     ("description", `String dashboard.about);
                     ("tags", `List (List.map (fun tag -> `String tag) dashboard.tags));
                     ("panelCount", `Int (List.length dashboard.panels));
                     ( "panels",
                       `List
                         (List.mapi
                            (fun i (panel : panel) ->
                              `Assoc [ ("id", `Int (i + 1)); ("title", `String panel.title); ("type", `String (drawing_name panel.drawing)); ("queryCount", `Int 1) ])
                            dashboard.panels) );
                     ("timeRange", `Assoc [ ("from", `String "now-2h"); ("to", `String "now") ]);
                     ("refresh", `String "30s");
                     ("meta", meta dashboard);
                   ])));
    };
    {
      name = "get_dashboard_panel_queries";
      about = "The queries of a dashboard's panels with their datasource.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "uid" `String "The dashboard uid.";
          Tool.optional "panelId" `Integer "Only this panel.";
          Tool.optional "variables" `Object "Values for the dashboard's variables.";
          Tool.optional "start" `String "Default now-1h.";
          Tool.optional "end" `String "Default now.";
        ];
      run =
        (fun arguments ->
          found arguments (fun dashboard ->
              let only = Yojson.Safe.Util.(to_int_option (member "panelId" arguments)) in
              Ok
                (`List
                   (List.concat
                      (List.mapi
                         (fun i (panel : panel) ->
                           if Option.fold ~none:true ~some:(fun id -> id = i + 1) only then
                             [ `Assoc [ ("title", `String panel.title); ("query", `String panel.expr); ("datasource", source_json); ("refId", `String "A") ] ]
                           else [])
                         dashboard.panels)))));
    };
    {
      name = "query_prometheus";
      about = "Run a PromQL query, as a range by default or as an instant.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "datasourceUid" `String "The Prometheus datasource uid.";
          Tool.required "expr" `String "The PromQL expression.";
          Tool.optional "startTime" `String "RFC3339 or relative such as now-2h; needed for a range.";
          Tool.required "endTime" `String "RFC3339 or relative such as now.";
          Tool.optional "stepSeconds" `Integer "The step of a range.";
          Tool.optional "queryType" `String "range (the default) or instant.";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "datasourceUid") (fun uid ->
              Result.bind (Tool.given arguments "expr") (fun expr ->
                  Result.bind (Tool.given arguments "endTime") (fun _ ->
                      if not (List.exists (fun (source : datasource) -> source.uid = uid) world.datasources) then Error (Tool.unknown "datasource" (`String uid))
                      else
                        let series = series_of expr and start = Demo_sentry.seconds world.start in
                        let metric = `Assoc (("__name__", `String series.metric) :: List.map (fun (key, value) -> (key, `String value)) series.labels) in
                        let point i value = `List [ `Int (start + (i * 600)); `String (Printf.sprintf "%g" value) ] in
                        match Option.value ~default:"range" (Tool.text arguments "queryType") with
                        | "instant" ->
                            let last = List.length series.values - 1 in
                            Ok (`Assoc [ ("data", `List [ `Assoc [ ("metric", metric); ("value", point last (List.nth series.values last)) ] ]) ])
                        | "range" ->
                            Result.map
                              (fun _ -> `Assoc [ ("data", `List [ `Assoc [ ("metric", metric); ("values", `List (List.mapi point series.values)) ] ]) ])
                              (Tool.given arguments "startTime")
                        | other -> Error { Tool.code = "invalid_query_type"; id = `String other; text = "invalid query type: " ^ other }))));
    };
    {
      name = "list_prometheus_metric_names";
      about = "Metric names of a Prometheus datasource.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "datasourceUid" `String "The Prometheus datasource uid.";
          Tool.optional "regex" `String "Part of the name.";
          Tool.optional "limit" `Integer "Default 10.";
          Tool.optional "page" `Integer "From 1.";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              let names =
                List.sort_uniq compare
                  (List.filter_map
                     (fun (series : series) -> if mentions series.metric (Option.value ~default:"" (Tool.text arguments "regex")) then Some series.metric else None)
                     (fallback :: others))
              in
              `List (List.map (fun name -> `String name) (fst (page arguments ~default:10 names))))
            (Tool.given arguments "datasourceUid"));
    };
    {
      name = "alerting_rules_read";
      about = "List alert rules with their state, or get one by uid.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "operation" (`Choice [ "list"; "get"; "versions" ]) "What to read.";
          Tool.optional "rule_uid" `String "For get.";
          Tool.optional "folder_uid" `String "Only this folder.";
          Tool.optional "rule_group" `String "Only this group.";
          Tool.optional "search_rule_name" `String "Part of the title.";
          Tool.optional "states" `Strings "firing, pending, normal.";
          Tool.optional "rule_limit" `Integer "Default 200.";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "operation") (function
            | "list" ->
                let states = strings arguments "states" in
                Ok
                  (`Assoc
                     [
                       ( "rules",
                         `List
                           (List.filter_map
                              (fun (rule : rule) ->
                                if
                                  (states = [] || List.mem (state_name rule.state) states)
                                  && mentions rule.title (Option.value ~default:"" (Tool.text arguments "search_rule_name"))
                                  && Option.fold ~none:true ~some:(fun uid -> uid = rule.folder) (Tool.text arguments "folder_uid")
                                  && Option.fold ~none:true ~some:(fun group -> group = rule.group) (Tool.text arguments "rule_group")
                                then Some (`Assoc (rule_fields rule))
                                else None)
                              world.rules) );
                       ("truncated", `Bool false);
                     ])
            | "get" ->
                Result.bind (Tool.given arguments "rule_uid") (fun uid ->
                    Option.fold
                      ~none:(Error (Tool.unknown "rule" (`String uid)))
                      ~some:(fun (rule : rule) ->
                        Ok
                          (`Assoc
                             (rule_fields rule
                             @ [
                                 ("condition", `String "A");
                                 ("is_paused", `Bool false);
                                 ( "data",
                                   `List
                                     [
                                       `Assoc
                                         [
                                           ("refId", `String "A");
                                           ("datasourceUid", `String (Option.fold ~none:"" ~some:(fun (source : datasource) -> source.uid) default_source));
                                           ("model", `Assoc [ ("expr", `String rule.expr) ]);
                                         ];
                                     ] );
                               ])))
                      (List.find_opt (fun (rule : rule) -> rule.uid = uid) world.rules))
            | other -> Error { Tool.code = "unsupported_operation"; id = `String other; text = "unsupported operation " ^ other }));
    };
    {
      name = "alerting_silences_read";
      about = "List silences, or get one by id.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "operation" (`Choice [ "list"; "get" ]) "What to read.";
          Tool.optional "silence_id" `String "For get.";
          Tool.optional "rule_uid" `String "Only silences of this alert rule.";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "operation") (function
            | "list" ->
                let all = List.sort (fun (a : silence) b -> compare a.id b.id) (List.of_seq (Hashtbl.to_seq_values silences)) in
                Ok
                  (`List
                     (List.filter_map
                        (fun (silence : silence) ->
                          if Option.fold ~none:true ~some:(fun uid -> List.mem ("__alert_rule_uid__", uid) silence.matchers) (Tool.text arguments "rule_uid") then
                            Some (silence_json silence)
                          else None)
                        all))
            | "get" ->
                Result.bind (Tool.given arguments "silence_id") (fun id ->
                    Option.to_result ~none:(Tool.unknown "silence" (`String id)) (Option.map silence_json (Hashtbl.find_opt silences id)))
            | other -> Error { Tool.code = "unsupported_operation"; id = `String other; text = "unsupported operation " ^ other }));
    };
    {
      name = "alerting_silences_write";
      about = "Create, update or expire a silence; match __alert_rule_uid__ to mute one rule.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "operation" (`Choice [ "create"; "update"; "delete" ]) "What to do.";
          Tool.optional "silence_id" `String "For update and delete.";
          Tool.optional "matchers" `Objects "[{name, value, isRegex, isEqual}], at least one for create.";
          Tool.optional "starts_at" `String "RFC3339.";
          Tool.optional "ends_at" `String "RFC3339.";
          Tool.optional "comment" `String "Why.";
          Tool.optional "created_by" `String "Who.";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "operation") (function
            | ("create" | "update") as operation ->
                let matchers =
                  match Yojson.Safe.Util.member "matchers" arguments with
                  | `List items ->
                      List.filter_map
                        (fun item -> Option.bind (Tool.text item "name") (fun name -> Option.map (fun value -> (name, value)) (Tool.text item "value")))
                        items
                  | _ -> []
                in
                Result.bind (Tool.given arguments "starts_at") (fun starts ->
                    Result.bind (Tool.given arguments "ends_at") (fun ends ->
                        Result.bind (Tool.given arguments "comment") (fun comment ->
                            let id =
                              match operation with
                              | "update" -> Tool.given arguments "silence_id"
                              | _ -> Ok (Printf.sprintf "silence-%03d" (Hashtbl.length silences + 1))
                            in
                            Result.bind id (fun id ->
                                if matchers = [] then Error { Tool.code = "missing_argument"; id = `String "matchers"; text = "Missing argument matchers" }
                                else begin
                                  Hashtbl.replace silences id
                                    { id; matchers; starts; ends; comment; author = Option.value ~default:"grafana-assistant" (Tool.text arguments "created_by"); standing = `Active };
                                  Ok (`Assoc [ ("silenceID", `String id) ])
                                end))))
            | "delete" ->
                Result.bind (Tool.given arguments "silence_id") (fun id ->
                    Option.fold
                      ~none:(Error (Tool.unknown "silence" (`String id)))
                      ~some:(fun silence ->
                        Hashtbl.replace silences id { silence with standing = `Expired };
                        Ok (`Assoc [ ("status", `String "deleted"); ("silence_id", `String id) ]))
                      (Hashtbl.find_opt silences id))
            | other -> Error { Tool.code = "unsupported_operation"; id = `String other; text = "unsupported operation " ^ other }));
    };
    {
      name = "generate_deeplink";
      about = "A URL to a dashboard, a panel or Explore in Grafana.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "resourceType" `String "dashboard, panel or explore.";
          Tool.optional "dashboardUid" `String "For dashboard and panel.";
          Tool.optional "datasourceUid" `String "For explore.";
          Tool.optional "panelId" `Integer "For panel.";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "resourceType") (fun kind ->
              let dashboard = Tool.given arguments "dashboardUid" in
              match lower kind with
              | "dashboard" -> Result.map (fun uid -> `String (world.site ^ "/d/" ^ uid)) dashboard
              | "panel" ->
                  Result.bind dashboard (fun uid ->
                      Result.map (fun panel -> `String (Printf.sprintf "%s/d/%s?viewPanel=%d" world.site uid panel)) (Tool.given_number arguments "panelId"))
              | "explore" -> Result.map (fun uid -> `String (world.site ^ "/explore?left=" ^ uid)) (Tool.given arguments "datasourceUid")
              | other -> Error { Tool.code = "unsupported_resource"; id = `String other; text = "unsupported resource type " ^ other }));
    };
  ]
