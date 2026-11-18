let series ~start:(hour, minute) ~step values =
  `List
    (List.mapi
       (fun i value ->
         let at = (hour * 60) + minute + (i * step) in
         `Assoc [ ("time", `String (Printf.sprintf "%02d:%02d" (at / 60 mod 24) (at mod 60))); ("value", `Float value) ])
       values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let mentions text word =
  let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
  let n = String.length word in
  let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
  at 0

let gitlab { World.Gitlab.repository; merge_requests; pipelines } =
  let pipelines = ref pipelines in
  let pipeline (id, branch, status, stage, duration, author, created) =
    `Assoc
      [
        ("id", `Int id);
        ("ref", `String branch);
        ("status", `String status);
        ("stage", `String stage);
        ("duration", `Int duration);
        ("author", `String author);
        ("created", `String created);
      ]
  in
  [
    {
      Tool.name = "list_merge_requests";
      about = "Merge requests in the " ^ repository ^ " repository.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "opened, merged or all" ];
      run =
        (fun arguments ->
          let state = Option.value ~default:"all" (Tool.text arguments "state") in
          Ok
            (`Assoc
               [
                 ( "merge_requests",
                   `List
                     (List.map
                        (fun (iid, title, author, st, branch, issue) ->
                              `Assoc
                                [
                                  ("iid", `Int iid);
                                  ("title", `String title);
                                  ("author", `String author);
                                  ("state", `String st);
                                  ("source_branch", `String branch);
                                  ( "pipeline",
                                    `String
                                      (Option.fold ~none:"none"
                                         ~some:(fun (_, _, status, _, _, _, _) -> status)
                                         (List.find_opt (fun (_, b, _, _, _, _, _) -> b = branch) !pipelines)) );
                                  ("issue", `String issue);
                                ])
                        (List.filter (fun (_, _, _, st, _, _) -> state = "all" || state = st) merge_requests)) );
               ]));
    };
    {
      name = "list_pipelines";
      about = repository ^ " pipelines, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "ref" `String "Branch, e.g. main" ];
      run =
        (fun arguments ->
          let keeps (_, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "ref") in
          Ok (`Assoc [ ("pipelines", `List (List.map pipeline (List.filter keeps !pipelines))) ]));
    };
    {
      name = "retry_pipeline";
      about = "Retry the failed and canceled jobs of a pipeline.";
      access = Tool.Changes;
      fields = [ Tool.required "pipeline_id" `Integer "Pipeline id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "pipeline_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "pipeline" (`Int id))
                (Option.map
                   (fun (i, branch, _, stage, _, author, _) ->
                     let retried = (i, branch, "running", stage, 0, author, clock ()) in
                     pipelines := List.map (fun ((i', _, _, _, _, _, _) as p) -> if i' = id then retried else p) !pipelines;
                     pipeline retried)
                   (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !pipelines))));
    };
  ]

let vercel { World.Vercel.repository; deployments; failures } =
  let deployments = ref deployments in
  let deployment (id, project, state, target, branch, commit, author, created) =
    `Assoc
      [
        ("id", `String id);
        ("url", `String (project ^ "-" ^ String.lowercase_ascii (String.sub id 4 (String.length id - 4)) ^ ".vercel.app"));
        ("project", `String project);
        ("state", `String state);
        ("target", `String target);
        ("branch", `String branch);
        ("commit", `String commit);
        ("author", `String author);
        ("created", `String created);
      ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "deploymentId") (fun id ->
        Option.to_result ~none:(Tool.unknown "deployment" (`String id)) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) !deployments))
  in
  [
    {
      Tool.name = "list_deployments";
      about = "Deployments of the team's projects, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "projectId" `String "Project name" ];
      run =
        (fun arguments ->
          let keeps (_, project, _, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = project) (Tool.text arguments "projectId") in
          Ok (`Assoc [ ("deployments", `List (List.map deployment (List.filter keeps !deployments))) ]));
    };
    {
      name = "get_deployment_build_logs";
      about = "Build log of a deployment.";
      access = Tool.Reads;
      fields = [ Tool.required "deploymentId" `String "Deployment id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, state, _, branch, _, author, _) ->
              let start = [ "Cloning " ^ repository ^ " (Branch: " ^ branch ^ ")"; "Installing dependencies…"; "Running \"npm run build\"" ] in
              let rest =
                match state with
                | "ERROR" -> Option.value ~default:[ "Error: Command \"npm run build\" exited with 1" ] (List.assoc_opt id failures)
                | "BUILDING" -> [ "Creating an optimized production build…" ]
                | "CANCELED" -> [ "Build canceled by " ^ author ]
                | _ -> [ "Compiled successfully in 48s"; "Deployment completed" ]
              in
              `Assoc [ ("deployment", `String id); ("lines", `List (List.map (fun line -> `String line) (start @ rest))) ])
            (found arguments));
    };
    {
      name = "redeploy";
      about = "Rebuild and redeploy a deployment from the same commit.";
      access = Tool.Changes;
      fields = [ Tool.required "deploymentId" `String "Deployment id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, project, _, target, branch, commit, _, _) ->
              let fresh = ("dpl_r" ^ string_of_int (List.length !deployments) ^ "Xk", project, "BUILDING", target, branch, commit, "You", clock ()) in
              deployments := fresh :: !deployments;
              deployment fresh)
            (found arguments));
    };
  ]

let datadog { World.Datadog.monitors; statuses; metrics; logs } =
  let statuses = Hashtbl.of_seq (List.to_seq statuses) in
  let monitor (id, name, service, query, priority, triggered) =
    `Assoc
      [
        ("id", `Int id);
        ("name", `String name);
        ("status", `String (Option.value ~default:"OK" (Hashtbl.find_opt statuses id)));
        ("service", `String service);
        ("query", `String query);
        ("priority", `String priority);
        ("last_triggered", `String triggered);
      ]
  in
  [
    {
      Tool.name = "get_monitors";
      about = "Datadog monitors with their status.";
      access = Tool.Reads;
      fields = [ Tool.optional "service" `String "Service name" ];
      run =
        (fun arguments ->
          let keeps (_, _, service, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = service) (Tool.text arguments "service") in
          Ok (`Assoc [ ("monitors", `List (List.map monitor (List.filter keeps monitors))) ]));
    };
    {
      name = "query_metrics";
      about = "A metric over the last two hours in 5-minute steps, picked by the words of the query: error, latency, rps and the like.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "For example: error rate" ];
      run =
        (fun arguments ->
          let fallback, others = metrics in
          let _, query, unit, values =
            Option.value ~default:fallback
              (Option.bind (Tool.text arguments "query") (fun asked ->
                   List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) (fallback :: others)))
          in
          Ok (`Assoc [ ("query", `String query); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:5 values) ]));
    };
    {
      name = "search_logs";
      about = "Prod logs for the last hour; filter by service or substring.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Service or text" ];
      run =
        (fun arguments ->
          let keeps (_, service, _, message) =
            Option.fold ~none:true ~some:(fun asked -> asked = service || mentions message asked) (Tool.text arguments "query")
          in
          Ok
            (`Assoc
               [
                 ( "logs",
                   `List
                     (List.map
                        (fun (time, service, status, message) ->
                          `Assoc [ ("time", `String time); ("service", `String service); ("status", `String status); ("message", `String message) ])
                        (List.filter keeps logs)) );
               ]));
    };
    {
      name = "mute_monitor";
      about = "Mute a monitor while we fix things.";
      access = Tool.Changes;
      fields = [ Tool.required "monitor_id" `Integer "Monitor id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "monitor_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "monitor" (`Int id))
                (Option.map
                   (fun found ->
                     Hashtbl.replace statuses id "Muted";
                     monitor found)
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) monitors))));
    };
  ]

let pagerduty { World.Pagerduty.incidents; statuses; oncalls } =
  let statuses = Hashtbl.of_seq (List.to_seq statuses) in
  let status id = Option.value ~default:"triggered" (Hashtbl.find_opt statuses id) in
  let incident (id, title, service, urgency, created, assignee) =
    `Assoc
      [
        ("id", `String id);
        ("title", `String title);
        ("status", `String (status id));
        ("service", `String service);
        ("urgency", `String urgency);
        ("created", `String created);
        ("assignee", `String assignee);
      ]
  in
  let move target arguments =
    Result.bind (Tool.given arguments "incident_id") (fun id ->
        Result.bind
          (Option.to_result ~none:(Tool.unknown "incident" (`String id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) incidents))
          (fun found ->
            match status id with
            | "resolved" -> Error { Tool.code = "already_resolved"; id = `String id; text = "Incident " ^ id ^ " is already resolved" }
            | _ ->
                Hashtbl.replace statuses id target;
                Ok (incident found)))
  in
  [
    {
      Tool.name = "list_incidents";
      about = "Incidents in the team's services, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "triggered, acknowledged or resolved" ];
      run =
        (fun arguments ->
          let keeps (id, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status id) (Tool.text arguments "status") in
          Ok (`Assoc [ ("incidents", `List (List.map incident (List.filter keeps incidents))) ]));
    };
    {
      name = "list_oncalls";
      about = "Who is on call now, by schedule and escalation level.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "oncalls",
                   `List
                     (List.map
                        (fun (schedule, level, user, start, finish) ->
                          `Assoc [ ("schedule", `String schedule); ("level", `Int level); ("user", `String user); ("start", `String start); ("end", `String finish) ])
                        oncalls) );
               ]));
    };
    {
      name = "acknowledge_incident";
      about = "Acknowledge an incident.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Incident id" ];
      run = (fun arguments -> move "acknowledged" arguments);
    };
    {
      name = "resolve_incident";
      about = "Resolve an incident.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Incident id" ];
      run = (fun arguments -> move "resolved" arguments);
    };
  ]

let grafana { World.Grafana.dashboards; queries; rules } =
  [
    {
      Tool.name = "search_dashboards";
      about = "Grafana dashboards; filter by a substring of the title.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of the title" ];
      run =
        (fun arguments ->
          let keeps (_, title, _, _) = Option.fold ~none:true ~some:(mentions title) (Tool.text arguments "query") in
          Ok
            (`Assoc
               [
                 ( "dashboards",
                   `List
                     (List.map
                        (fun (uid, title, folder, tags) ->
                          `Assoc
                            [
                              ("uid", `String uid);
                              ("title", `String title);
                              ("folder", `String folder);
                              ("tags", `List (List.map (fun tag -> `String tag) tags));
                            ])
                        (List.filter keeps dashboards)) );
               ]));
    };
    {
      name = "query_prometheus";
      about = "A PromQL query over the last two hours in 10-minute steps, picked by the words of the expression.";
      access = Tool.Reads;
      fields = [ Tool.optional "expr" `String "PromQL expression" ];
      run =
        (fun arguments ->
          let fallback, others = queries in
          let _, expr, unit, values =
            Option.value ~default:fallback
              (Option.bind (Tool.text arguments "expr") (fun asked ->
                   List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) (fallback :: others)))
          in
          Ok (`Assoc [ ("expr", `String expr); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:10 values) ]));
    };
    {
      name = "list_alert_rules";
      about = "Grafana alert rules and their state.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "rules",
                   `List
                     (List.map
                        (fun (uid, title, state, service, wait) ->
                          `Assoc [ ("uid", `String uid); ("title", `String title); ("state", `String state); ("service", `String service); ("for", `String wait) ])
                        rules) );
               ]));
    };
  ]

let kubernetes { World.Kubernetes.namespace; deployments; troubles; logs; quiet } =
  let replicas = Hashtbl.of_seq (List.to_seq (List.map (fun (name, _, _, _, count) -> (name, count)) deployments)) in
  let suffixes = [ "x7k2p"; "m4q9z"; "b8n3r"; "t2w6d"; "h5j1c"; "f9v4s"; "q3l8m"; "z6y2a" ] in
  let pods (name, hash, _, age, _) =
    List.filteri (fun i _ -> i < Option.value ~default:0 (Hashtbl.find_opt replicas name)) suffixes
    |> List.mapi (fun i suffix ->
           let status, ready, restarts =
             Option.fold ~none:("Running", "1/1", 0)
               ~some:(fun (_, _, status, ready, restarts) -> (status, ready, restarts))
               (List.find_opt (fun (owner, index, _, _, _) -> owner = name && index = i) troubles)
           in
           (name, String.concat "-" [ name; hash; suffix ], status, ready, restarts, age, "node-" ^ string_of_int ((i mod 3) + 1)))
  in
  let deployment ((name, _, image, age, _) as found) =
    `Assoc
      [
        ("name", `String name);
        ("namespace", `String namespace);
        ("replicas", `Int (Option.value ~default:0 (Hashtbl.find_opt replicas name)));
        ("ready", `Int (List.length (List.filter (fun (_, _, status, _, _, _, _) -> status = "Running") (pods found))));
        ("image", `String image);
        ("age", `String age);
      ]
  in
  [
    {
      Tool.name = "pods_list";
      about = "Pods in the prod cluster.";
      access = Tool.Reads;
      fields = [ Tool.optional "namespace" `String "Namespace, all by default" ];
      run =
        (fun arguments ->
          let shown = Option.fold ~none:deployments ~some:(fun wanted -> if wanted = namespace then deployments else []) (Tool.text arguments "namespace") in
          Ok
            (`Assoc
               [
                 ( "pods",
                   `List
                     (List.concat_map
                        (fun found ->
                          List.map
                            (fun (_, name, status, ready, restarts, age, node) ->
                              `Assoc
                                [
                                  ("name", `String name);
                                  ("namespace", `String namespace);
                                  ("status", `String status);
                                  ("ready", `String ready);
                                  ("restarts", `Int restarts);
                                  ("age", `String age);
                                  ("node", `String node);
                                ])
                            (pods found))
                        shown) );
               ]));
    };
    {
      name = "deployments_list";
      about = "Deployments in the prod cluster, with replicas.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("deployments", `List (List.map deployment deployments)) ]));
    };
    {
      name = "pods_log";
      about = "Latest lines of a pod log.";
      access = Tool.Reads;
      fields = [ Tool.required "name" `String "Pod name" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "name") (fun pod ->
              Option.to_result ~none:(Tool.unknown "pod" (`String pod))
                (Option.map
                   (fun (owner, _, _, _, _, _, _) ->
                     `Assoc
                       [ ("pod", `String pod); ("lines", `List (List.map (fun line -> `String line) (Option.value ~default:quiet (List.assoc_opt owner logs)))) ])
                   (List.find_opt (fun (_, name, _, _, _, _, _) -> name = pod) (List.concat_map pods deployments)))));
    };
    {
      name = "deployments_scale";
      about = "Change the replica count of a deployment (0–8).";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "Deployment name"; Tool.required "replicas" `Integer "How many replicas" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "name") (fun name ->
              Result.bind (Tool.given_number arguments "replicas") (fun count ->
                  Result.bind
                    (Option.to_result ~none:(Tool.unknown "deployment" (`String name)) (List.find_opt (fun (n, _, _, _, _) -> n = name) deployments))
                    (fun found ->
                      if count < 0 || count > List.length suffixes then Error { Tool.code = "out_of_range"; id = `Int count; text = "The demo cluster allows 0 to 8 replicas" }
                      else (
                        Hashtbl.replace replicas name count;
                        Ok (deployment found))))));
    };
  ]

let postgres { World.Postgres.database; tables } =
  let named name = Option.to_result ~none:(Tool.unknown "table" (`String name)) (List.find_opt (fun (table, _, _) -> table = name) tables) in
  let answer columns rows =
    `Assoc
      [
        ("columns", `List (List.map (fun column -> `String column) columns));
        ("rows", `List (List.map (fun row -> `Assoc (List.combine columns row)) rows));
        ("rowCount", `Int (List.length rows));
      ]
  in
  let cell column (_, columns, _) row =
    Option.to_result ~none:(Tool.unknown "column" (`String column)) (List.assoc_opt column (List.combine (List.map fst columns) row))
  in
  [
    {
      Tool.name = "list_tables";
      about = "Tables of the " ^ database ^ " database (read-only), with column types.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "tables",
                   `List
                     (List.map
                        (fun (name, columns, rows) ->
                          `Assoc
                            [
                              ("name", `String name);
                              ("rows", `Int (List.length rows));
                              ("columns", `List (List.map (fun (column, _) -> `String column) columns));
                              ("types", `List (List.map (fun (column, kind) -> `Assoc [ ("column", `String column); ("type", `String kind) ]) columns));
                            ])
                        tables) );
               ]));
    };
    {
      name = "query";
      about =
        "Read-only. Understands: SELECT * FROM table [LIMIT n]; SELECT * FROM table WHERE column = '…'; SELECT column, count(*) FROM table GROUP BY column; SELECT count(*) FROM table.";
      access = Tool.Reads;
      fields = [ Tool.required "sql" `String "SQL query" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "sql") (fun sql ->
              let words =
                String.map (fun c -> match c with '\n' | '\t' | '\r' | ';' -> ' ' | other -> other) sql
                |> String.split_on_char ' '
                |> List.filter (fun word -> word <> "")
                |> List.map (fun word -> if String.starts_with ~prefix:"'" word then String.concat "" (String.split_on_char '\'' word) else String.lowercase_ascii word)
              in
              let shown value = match value with `String text -> text | `Int number -> string_of_int number | `Bool truth -> string_of_bool truth | `Null -> "null" | other -> Yojson.Safe.to_string other in
              match words with
              | [ "select"; "*"; "from"; name ] -> Result.map (fun (_, columns, rows) -> answer (List.map fst columns) rows) (named name)
              | [ "select"; "*"; "from"; name; "limit"; n ] ->
                  Result.bind (named name) (fun (_, columns, rows) ->
                      Option.to_result ~none:{ Tool.code = "invalid_limit"; id = `String n; text = "LIMIT must be a number" }
                        (Option.map (fun n -> answer (List.map fst columns) (List.filteri (fun i _ -> i < n) rows)) (int_of_string_opt n)))
              | [ "select"; "*"; "from"; name; "where"; column; "="; wanted ] ->
                  Result.bind (named name) (fun ((_, columns, rows) as table) ->
                      Result.map
                        (fun kept -> answer (List.map fst columns) (List.filter_map Fun.id kept))
                        (List.fold_right
                           (fun row kept ->
                             Result.bind kept (fun rest -> Result.map (fun value -> (if shown value = wanted then Some row else None) :: rest) (cell column table row)))
                           rows (Ok [])))
              | [ "select"; grouped; "count(*)"; "from"; name; "group"; "by"; column ] when grouped = column ^ "," ->
                  Result.bind (named name) (fun ((_, _, rows) as table) ->
                      Result.map
                        (fun values ->
                          answer [ column; "count" ]
                            (List.map
                               (fun value -> [ value; `Int (List.length (List.filter (fun other -> other = value) values)) ])
                               (List.sort_uniq compare values)))
                        (List.fold_right (fun row kept -> Result.bind kept (fun rest -> Result.map (fun value -> value :: rest) (cell column table row))) rows (Ok [])))
              | [ "select"; "count(*)"; "from"; name ] -> Result.map (fun (_, _, rows) -> answer [ "count" ] [ [ `Int (List.length rows) ] ]) (named name)
              | "select" :: _ -> Error { Tool.code = "unsupported_query"; id = `String sql; text = "The demo database only understands the queries listed in the tool description" }
              | _ -> Error { Tool.code = "read_only"; id = `String sql; text = "Read-only: only SELECT queries are allowed" }));
    };
  ]

let stripe { World.Stripe.currency; available; pending; intents } =
  let refunded = Hashtbl.create 8 in
  let refunds = ref 0 in
  let intent (id, amount, customer, description, status, error) =
    `Assoc
      [
        ("id", `String id);
        ("amount", `Int amount);
        ("amount_refunded", `Int (Option.value ~default:0 (Hashtbl.find_opt refunded id)));
        ("currency", `String currency);
        ("status", `String status);
        ("customer", `String customer);
        ("description", `String description);
        ("error", `String error);
      ]
  in
  [
    {
      Tool.name = "retrieve_balance";
      about = "Account balance in the smallest currency unit.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          let back = Hashtbl.fold (fun _ amount sum -> sum + amount) refunded 0 in
          Ok (`Assoc [ ("available", `Int (available - back)); ("pending", `Int pending); ("currency", `String currency) ]));
    };
    {
      name = "list_payment_intents";
      about = "Today's payments, amounts in the smallest currency unit.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "succeeded, processing, requires_payment_method, canceled" ];
      run =
        (fun arguments ->
          let keeps (_, _, _, _, status, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status) (Tool.text arguments "status") in
          Ok (`Assoc [ ("payment_intents", `List (List.map intent (List.filter keeps intents))) ]));
    };
    {
      name = "create_refund";
      about = "Refund a payment in full or in part.";
      access = Tool.Changes;
      fields =
        [ Tool.required "payment_intent" `String "Payment id"; Tool.optional "amount" `Integer "Amount in the smallest currency unit, the remainder by default" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "payment_intent") (fun id ->
              Result.bind
                (Option.to_result ~none:(Tool.unknown "payment" (`String id)) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) intents))
                (fun (_, total, _, _, status, _) ->
                  let left = total - Option.value ~default:0 (Hashtbl.find_opt refunded id) in
                  let amount = Tool.number arguments "amount" ~default:left in
                  match status with
                  | "succeeded" when amount > 0 && amount <= left ->
                      Hashtbl.replace refunded id (total - left + amount);
                      incr refunds;
                      Ok
                        (`Assoc
                           [
                             ("id", `String ("re_3QKr" ^ string_of_int !refunds));
                             ("payment_intent", `String id);
                             ("amount", `Int amount);
                             ("currency", `String currency);
                             ("status", `String "succeeded");
                             ("created", `String (clock ()));
                           ])
                  | "succeeded" when left = 0 -> Error { Tool.code = "already_refunded"; id = `String id; text = "Payment " ^ id ^ " is already fully refunded" }
                  | "succeeded" -> Error { Tool.code = "out_of_range"; id = `String id; text = Printf.sprintf "You can refund 1 to %d" left }
                  | other -> Error { Tool.code = "not_refundable"; id = `String id; text = "Payment is " ^ other ^ ", nothing to refund" })));
    };
  ]

let aws { World.Aws.account; instances; stopped; alarms; metrics } =
  let states = Hashtbl.of_seq (List.to_seq (List.map (fun id -> (id, "stopped")) stopped)) in
  let instance (id, name, kind, zone, cpu) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("type", `String kind);
        ("state", `String (Option.value ~default:"running" (Hashtbl.find_opt states id)));
        ("az", `String zone);
        ("cpu", `Int cpu);
      ]
  in
  [
    {
      Tool.name = "get_active_alarms";
      about = "CloudWatch alarms that are firing.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "alarms",
                   `List
                     (List.map
                        (fun (name, state, namespace, metric, threshold, since) ->
                          `Assoc
                            [
                              ("name", `String name);
                              ("state", `String state);
                              ("namespace", `String namespace);
                              ("metric", `String metric);
                              ("threshold", `String threshold);
                              ("since", `String since);
                            ])
                        alarms) );
               ]));
    };
    {
      name = "get_metric_data";
      about = "A CloudWatch metric over two hours in 10-minute steps, picked by the words of the metric name.";
      access = Tool.Reads;
      fields = [ Tool.optional "metric" `String "Metric name" ];
      run =
        (fun arguments ->
          let fallback, others = metrics in
          let _, namespace, metric, unit, values =
            Option.value ~default:fallback
              (Option.bind (Tool.text arguments "metric") (fun asked ->
                   List.find_opt (fun (keys, _, _, _, _) -> List.exists (mentions asked) keys) (fallback :: others)))
          in
          Ok
            (`Assoc
               [ ("namespace", `String namespace); ("metric", `String metric); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:10 values) ]));
    };
    {
      name = "describe_instances";
      about = "EC2 instances in the " ^ account ^ " account.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("instances", `List (List.map instance instances)) ]));
    };
    {
      name = "start_instances";
      about = "Start a stopped instance.";
      access = Tool.Changes;
      fields = [ Tool.required "instance_id" `String "Instance id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "instance_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "instance" (`String id))
                (Option.map
                   (fun found ->
                     Hashtbl.replace states id "running";
                     instance found)
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) instances))));
    };
  ]

let cloudflare { World.Cloudflare.zones; requests; errors; workers } =
  let ((_, main, _, traffic, _) as first), others = zones in
  let purged = Hashtbl.create 5 in
  let zone (id, name, plan, requests, threats) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("status", `String "active");
        ("plan", `String plan);
        ("requests", `Int requests);
        ("threats", `Int threats);
        ("last_purge", `String (Option.value ~default:"yesterday 18:12" (Hashtbl.find_opt purged name)));
      ]
  in
  let found name = Option.to_result ~none:(Tool.unknown "zone" (`String name)) (List.find_opt (fun (_, n, _, _, _) -> n = name) (first :: others)) in
  [
    {
      Tool.name = "zones_list";
      about = "Zones of the account with traffic for the last day.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("zones", `List (List.map zone (first :: others))) ]));
    };
    {
      name = "get_zone_analytics";
      about = "Zone requests and 5xx over two hours in 10-minute steps.";
      access = Tool.Reads;
      fields = [ Tool.optional "zone" `String ("Domain, " ^ main ^ " by default") ];
      run =
        (fun arguments ->
          let name = Option.value ~default:main (Tool.text arguments "zone") in
          Result.map
            (fun (_, _, _, daily, _) ->
              let scaled values = List.map (fun value -> Float.round (value *. float_of_int daily /. float_of_int traffic)) values in
              `Assoc
                [
                  ("zone", `String name);
                  ("requests", series ~start:(8, 0) ~step:10 (scaled requests));
                  ("errors", series ~start:(8, 0) ~step:10 (scaled errors));
                ])
            (found name));
    };
    {
      name = "workers_list";
      about = "Cloudflare Workers in the account.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "workers",
                   `List
                     (List.map
                        (fun (name, route, requests, errors, updated) ->
                          `Assoc
                            [ ("name", `String name); ("route", `String route); ("requests", `Int requests); ("errors", `Int errors); ("updated", `String updated) ])
                        workers) );
               ]));
    };
    {
      name = "purge_cache";
      about = "Purge a zone's cache entirely or for one path.";
      access = Tool.Changes;
      fields = [ Tool.required "zone" `String "Domain"; Tool.optional "path" `String "Path; without it, the whole cache" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "zone") (fun name ->
              Result.map
                (fun chosen ->
                  Hashtbl.replace purged name (clock ());
                  `Assoc [ ("zone", zone chosen); ("purged", `String (Option.value ~default:"everything" (Tool.text arguments "path"))) ])
                (found name)));
    };
  ]

let actions { World.Actions.repository; runs; run_states; jobs; job_states; failures } =
  let run_states = Hashtbl.of_seq (List.to_seq run_states) in
  let job_states = Hashtbl.of_seq (List.to_seq job_states) in
  let run (id, name, branch, pr, event, actor, duration, started) =
    let status, conclusion =
      match Option.value ~default:`Queued (Hashtbl.find_opt run_states id) with
      | `Queued -> ("queued", `Null)
      | `In_progress -> ("in_progress", `Null)
      | `Success -> ("completed", `String "success")
      | `Failure -> ("completed", `String "failure")
      | `Cancelled -> ("completed", `String "cancelled")
    in
    `Assoc
      [
        ("id", `Int id);
        ("name", `String name);
        ("branch", `String branch);
        ("pr", Option.fold ~none:`Null ~some:(fun number -> `Int number) pr);
        ("event", `String event);
        ("status", `String status);
        ("conclusion", conclusion);
        ("actor", `String actor);
        ("duration", `Int duration);
        ("started", `String started);
      ]
  in
  let job (id, _, name, duration) =
    let status, conclusion, step =
      match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
      | `Queued -> ("queued", `Null, `Null)
      | `In_progress -> ("in_progress", `Null, `Null)
      | `Success -> ("completed", `String "success", `Null)
      | `Failed_at step -> ("completed", `String "failure", `String step)
    in
    `Assoc
      [ ("id", `Int id); ("name", `String name); ("status", `String status); ("conclusion", conclusion); ("duration", `Int duration); ("failed_step", step) ]
  in
  let found arguments =
    Result.bind (Tool.given_number arguments "run_id") (fun id ->
        Option.to_result ~none:(Tool.unknown "run" (`Int id)) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) runs))
  in
  [
    {
      Tool.name = "list_workflow_runs";
      about = "GitHub Actions runs in " ^ repository ^ ", newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "branch" `String "Branch, e.g. main" ];
      run =
        (fun arguments ->
          let keeps (_, _, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "branch") in
          Ok (`Assoc [ ("workflow_runs", `List (List.map run (List.filter keeps runs))) ]));
    };
    {
      name = "list_workflow_jobs";
      about = "Jobs of one run.";
      access = Tool.Reads;
      fields = [ Tool.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _, _, _, _, _, _) -> `Assoc [ ("jobs", `List (List.map job (List.filter (fun (_, owner, _, _) -> owner = id) jobs))) ])
            (found arguments));
    };
    {
      name = "get_job_logs";
      about = "Job log.";
      access = Tool.Reads;
      fields = [ Tool.required "job_id" `Integer "Job id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "job_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "job" (`Int id))
                (Option.map
                   (fun (_, _, name, _) ->
                     let lines =
                       match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
                       | `Failed_at step -> Option.value ~default:[ "Running " ^ step; "Failed" ] (List.assoc_opt step failures)
                       | `Success -> [ "Running " ^ name; "All checks passed" ]
                       | `In_progress -> [ "Running " ^ name ^ "…" ]
                       | `Queued -> [ "Waiting for a runner…" ]
                     in
                     `Assoc [ ("job_id", `Int id); ("lines", `List (List.map (fun line -> `String line) lines)) ])
                   (List.find_opt (fun (i, _, _, _) -> i = id) jobs))));
    };
    {
      name = "rerun_failed_jobs";
      about = "Rerun the failed jobs of a run.";
      access = Tool.Changes;
      fields = [ Tool.required "run_id" `Integer "Run id" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _) as found) ->
              match Hashtbl.find_opt run_states id with
              | Some `Failure ->
                  Hashtbl.replace run_states id `In_progress;
                  List.iter
                    (fun (job, owner, _, _) ->
                      match Hashtbl.find_opt job_states job with
                      | Some (`Failed_at _) when owner = id -> Hashtbl.replace job_states job `In_progress
                      | _ -> ())
                    jobs;
                  Ok (run found)
              | _ -> Error { Tool.code = "no_failed_jobs"; id = `Int id; text = Printf.sprintf "Run %d has no failed jobs" id }));
    };
  ]

let launchdarkly { World.Launchdarkly.project; flags; states } =
  let states = Hashtbl.of_seq (List.to_seq states) in
  let flag (key, name, maintainer, issue, _) =
    let state, rollout, updated = Option.value ~default:(`Off, 0, "") (Hashtbl.find_opt states key) in
    [
      ("key", `String key);
      ("name", `String name);
      ("kind", `String "boolean");
      ("on", `Bool (state = `On));
      ("rollout", `Int rollout);
      ("environment", `String "production");
      ("maintainer", `String maintainer);
      ("issue", `String issue);
      ("updated", `String updated);
    ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "flagKey") (fun key ->
        Option.to_result ~none:(Tool.unknown "flag" (`String key)) (List.find_opt (fun (k, _, _, _, _) -> k = key) flags))
  in
  [
    {
      Tool.name = "list-feature-flags";
      about = "Flags of the " ^ project ^ " project in the production environment.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("flags", `List (List.map (fun found -> `Assoc (flag found)) flags)) ]));
    };
    {
      name = "get-feature-flag";
      about = "One flag with its description.";
      access = Tool.Reads;
      fields = [ Tool.required "flagKey" `String "Flag key" ];
      run =
        (fun arguments ->
          Result.map (fun ((_, _, _, _, description) as found) -> `Assoc (flag found @ [ ("description", `String description) ])) (found arguments));
    };
    {
      name = "patch-feature-flag";
      about = "Turn a flag on or off and set its rollout percentage. Without state it toggles the flag.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "flagKey" `String "Flag key";
          Tool.optional "state" `String "on or off";
          Tool.optional "rollout" `Integer "Percentage of users, 0–100";
        ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((key, _, _, _, _) as found) ->
              let current, rollout, _ = Option.value ~default:(`Off, 0, "") (Hashtbl.find_opt states key) in
              Result.bind
                (Option.fold
                   ~none:
                     (Ok
                        (Option.fold
                           ~none:(match current with `On -> `Off | `Off -> `On)
                           ~some:(fun _ -> current)
                           (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member "rollout" arguments))))
                   ~some:(function "on" -> Ok `On | "off" -> Ok `Off | other -> Error { Tool.code = "invalid_state"; id = `String other; text = "state must be on or off, not " ^ other })
                   (Tool.text arguments "state"))
                (fun next ->
                  let percent = Tool.number arguments "rollout" ~default:(match (current, next) with `Off, `On when rollout = 0 -> 100 | _ -> rollout) in
                  if percent < 0 || percent > 100 then Error { Tool.code = "out_of_range"; id = `Int percent; text = "rollout must be between 0 and 100" }
                  else (
                    Hashtbl.replace states key (next, percent, clock ());
                    Ok (`Assoc (flag found))))));
    };
  ]

let posthog { World.Posthog.project; insights } =
  let funnel steps =
    let first = Option.fold ~none:1 ~some:(fun (_, count) -> max 1 count) (List.nth_opt steps 0) in
    `List
      (List.map
         (fun (name, count) ->
           `Assoc [ ("name", `String name); ("count", `Int count); ("conversion", `Float (Float.round (float_of_int count *. 1000. /. float_of_int first) /. 10.)) ])
         steps)
  in
  let summary (id, name, description, updated, shape) =
    [
      ("id", `Int id);
      ("name", `String name);
      ("kind", `String (match shape with World.Posthog.Funnel _ -> "funnel" | World.Posthog.Trend _ -> "trend"));
      ("description", `String description);
      ("updated", `String updated);
    ]
  in
  [
    {
      Tool.name = "insights-get-all";
      about = "Saved insights of the " ^ project ^ " project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("insights", `List (List.map (fun insight -> `Assoc (summary insight)) insights)) ]));
    };
    {
      name = "insight-get";
      about = "Insight data: trend points or funnel steps.";
      access = Tool.Reads;
      fields = [ Tool.required "insightId" `Integer "Insight id" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "insightId") (fun id ->
              Option.to_result ~none:(Tool.unknown "insight" (`Int id))
                (Option.map
                   (fun ((_, _, _, _, shape) as insight) ->
                     `Assoc (summary insight @ [ (match shape with World.Posthog.Funnel steps -> ("steps", funnel steps) | World.Posthog.Trend { start; step; values } -> ("points", series ~start ~step values)) ]))
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) insights))));
    };
  ]

let docker { World.Docker.containers; states; images; logs; quiet } =
  let states = Hashtbl.of_seq (List.to_seq states) in
  let container (id, name, image, ports) =
    let state, status =
      match Option.value ~default:(`Up "2 hours") (Hashtbl.find_opt states id) with
      | `Up since -> ("running", "Up " ^ since)
      | `Exited (code, ago) -> ("exited", Printf.sprintf "Exited (%d) %s" code ago)
    in
    `Assoc [ ("id", `String id); ("name", `String name); ("image", `String image); ("state", `String state); ("status", `String status); ("ports", `String ports) ]
  in
  let found arguments =
    Result.bind (Tool.given arguments "container_id") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "container" (`String wanted)) (List.find_opt (fun (id, name, _, _) -> id = wanted || name = wanted) containers))
  in
  [
    {
      Tool.name = "list_containers";
      about = "Containers of the local docker compose.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("containers", `List (List.map container containers)) ]));
    };
    {
      name = "list_images";
      about = "Local images.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "images",
                   `List
                     (List.map
                        (fun (id, repository, tag, size, created) ->
                          `Assoc [ ("id", `String id); ("repository", `String repository); ("tag", `String tag); ("size", `String size); ("created", `String created) ])
                        images) );
               ]));
    };
    {
      name = "fetch_container_logs";
      about = "Latest lines of a container log.";
      access = Tool.Reads;
      fields = [ Tool.required "container_id" `String "Id or name" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, name, _, _) ->
              let lines = Option.value ~default:quiet (List.assoc_opt name logs) in
              `Assoc [ ("container", `String name); ("lines", `List (List.map (fun line -> `String line) lines)) ])
            (found arguments));
    };
    {
      name = "restart_container";
      about = "Restart a container.";
      access = Tool.Changes;
      fields = [ Tool.required "container_id" `String "Container id or name" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Up "Less than a second");
              container found)
            (found arguments));
    };
  ]

let servers (world : World.t) : (string * (unit -> Tool.t list)) list =
  [
    ("gitlab", fun () -> gitlab world.World.gitlab);
    ("vercel", fun () -> vercel world.World.vercel);
    ("datadog", fun () -> datadog world.World.datadog);
    ("pagerduty", fun () -> pagerduty world.World.pagerduty);
    ("grafana", fun () -> grafana world.World.grafana);
    ("kubernetes", fun () -> kubernetes world.World.kubernetes);
    ("postgres", fun () -> postgres world.World.postgres);
    ("stripe", fun () -> stripe world.World.stripe);
    ("aws", fun () -> aws world.World.aws);
    ("cloudflare", fun () -> cloudflare world.World.cloudflare);
    ("actions", fun () -> actions world.World.actions);
    ("launchdarkly", fun () -> launchdarkly world.World.launchdarkly);
    ("posthog", fun () -> posthog world.World.posthog);
    ("docker", fun () -> docker world.World.docker);
  ]
