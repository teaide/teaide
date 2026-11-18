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

let gitlab () =
  let merge_requests =
    [
      (42, "new-onboarding flag in the web config", "Misha", "opened", "infra/onboarding-flag", "KAI-105");
      (41, "Helm: memory limits and readiness for checkout", "Igor", "opened", "infra/checkout-limits", "KAI-111");
      (40, "Terraform: fallback SBP gateway", "Igor", "opened", "infra/sbp-fallback", "KAI-104");
      (39, "Datadog alert on checkout error rate", "Oleg", "merged", "infra/checkout-alert", "KAI-111");
      (38, "APNs: new push notification key", "Misha", "opened", "infra/apns-key", "KAI-108");
      (36, "Canary rollout of 2.4 to 10% of traffic", "Igor", "merged", "infra/canary-2.4", "KAI-101");
    ]
  in
  let pipelines =
    ref
      [
        (9814, "infra/apns-key", "running", "plan", 95, "Misha", "09:40");
        (9813, "infra/checkout-limits", "failed", "deploy-staging", 412, "Igor", "09:31");
        (9812, "infra/onboarding-flag", "success", "deploy-staging", 380, "Misha", "09:18");
        (9811, "infra/sbp-fallback", "success", "plan", 230, "Igor", "09:05");
        (9810, "main", "success", "deploy-prod", 655, "Igor", "08:44");
        (9809, "infra/checkout-alert", "success", "deploy-prod", 298, "Oleg", "08:20");
        (9808, "infra/canary-2.4", "success", "deploy-prod", 512, "Igor", "yesterday 19:02");
        (9807, "main", "canceled", "deploy-prod", 41, "Igor", "yesterday 18:40");
      ]
  in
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
      about = "Merge requests in the kaiten/infra repository (Helm, Terraform).";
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
      about = "kaiten/infra pipelines, newest first.";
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
      fields = [ Tool.required "pipeline_id" `Integer "Pipeline id, e.g. 9813" ];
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

let vercel () =
  let deployments =
    ref
      [
        ("dpl_4Dj8sK", "kaiten-web", "BUILDING", "preview", "fix/ios-push", "Fix push notifications on iOS 18 (#216)", "Misha", "09:41");
        ("dpl_6Fp1aZ", "kaiten-web", "ERROR", "preview", "feat/onboarding-screens", "Onboarding: screens 1–3 (#215)", "Lena", "09:22");
        ("dpl_5Ek9mQ", "kaiten-web", "READY", "preview", "fix/sbp-payments", "SBP: payments and refunds (#212)", "Igor", "09:02");
        ("dpl_7Hq2wR", "kaiten-web", "READY", "production", "main", "Release 2.4-rc3: new checkout", "Igor", "08:46");
        ("dpl_3Ci7tY", "kaiten-web", "READY", "production", "main", "Cuisine filter (#209)", "Igor", "yesterday 18:10");
        ("dpl_2Bh6uP", "kaiten-landing", "READY", "production", "main", "Friday promo banner", "Anya", "yesterday 12:30");
        ("dpl_1Ag5vN", "kaiten-landing", "CANCELED", "preview", "promo-copy", "Promo copy", "Anya", "yesterday 11:05");
      ]
  in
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
      about = "Deployments of the Kaiten team's projects, newest first.";
      access = Tool.Reads;
      fields = [ Tool.optional "projectId" `String "kaiten-web or kaiten-landing" ];
      run =
        (fun arguments ->
          let keeps (_, project, _, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = project) (Tool.text arguments "projectId") in
          Ok (`Assoc [ ("deployments", `List (List.map deployment (List.filter keeps !deployments))) ]));
    };
    {
      name = "get_deployment_build_logs";
      about = "Build log of a deployment.";
      access = Tool.Reads;
      fields = [ Tool.required "deploymentId" `String "Deployment id, e.g. dpl_6Fp1aZ" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, state, _, branch, _, _, _) ->
              let start = [ "Cloning github.com/kaiten/app (Branch: " ^ branch ^ ")"; "Installing dependencies…"; "Running \"npm run build\"" ] in
              let rest =
                match state with
                | "ERROR" ->
                    [
                      "src/onboarding/AddressStep.tsx(42,7): error TS2322: Type 'string | undefined' is not assignable to type 'string'.";
                      "Error: Command \"npm run build\" exited with 2";
                    ]
                | "BUILDING" -> [ "Creating an optimized production build…" ]
                | "CANCELED" -> [ "Build canceled by Anya" ]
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

let datadog () =
  let monitors =
    [
      (4101, "Checkout: error rate > 5%", "checkout", "sum(last_5m):errors{service:checkout} / hits{service:checkout} > 0.05", "P1", "08:56");
      (4107, "Checkout: orders without an address", "checkout", "logs(\"reading 'street'\").index(\"*\").rollup(\"count\").last(\"5m\") > 50", "P2", "08:58");
      (4102, "Payments: SBP p95 > 3s", "payments", "p95(last_10m):sbp.request.duration{env:prod} > 3000", "P2", "09:04");
      (4103, "Push: APNs delivery < 90%", "push", "avg(last_15m):push.delivered{platform:ios} / push.sent{platform:ios} < 0.9", "P3", "07:40");
      (4104, "API: 5xx > 1%", "api", "sum(last_5m):http.5xx{service:api} / http.requests{service:api} > 0.01", "P2", "yesterday 21:15");
      (4105, "Web: LCP p75 > 2.5s", "web", "p75(last_30m):rum.lcp{service:web} > 2500", "P3", "2 days ago");
      (4106, "Postgres: replica lag > 30s", "api", "max(last_5m):postgresql.replication_delay{env:prod} > 30", "P2", "yesterday 03:10");
    ]
  in
  let statuses =
    Hashtbl.of_seq (List.to_seq [ (4101, "Alert"); (4107, "Alert"); (4102, "Alert"); (4103, "Warn"); (4104, "OK"); (4105, "OK"); (4106, "OK") ])
  in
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
      fields = [ Tool.optional "service" `String "checkout, payments, push, api or web" ];
      run =
        (fun arguments ->
          let keeps (_, _, service, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = service) (Tool.text arguments "service") in
          Ok (`Assoc [ ("monitors", `List (List.map monitor (List.filter keeps monitors))) ]));
    };
    {
      name = "query_metrics";
      about = "A metric over the last two hours in 5-minute steps. Understands checkout error rate, SBP latency and api RPS.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "For example: sum:trace.http.errors{service:checkout}" ];
      run =
        (fun arguments ->
          let errors =
            ( [ "error"; "checkout" ],
              "sum:trace.http.request.errors{service:checkout}.as_rate() / hits * 100",
              "%",
              [ 0.4; 0.5; 0.4; 0.6; 0.5; 0.4; 0.5; 0.6; 0.5; 0.4; 0.7; 6.8; 8.4; 9.1; 8.7; 7.9; 8.2; 7.6; 7.1; 6.9; 7.4; 6.8; 6.5; 6.2 ] )
          in
          let metrics =
            [
              errors;
              ( [ "sbp"; "latency"; "payments"; "p95" ],
                "p95:sbp.request.duration{env:prod}",
                "ms",
                [ 410.; 430.; 420.; 450.; 440.; 460.; 430.; 470.; 520.; 610.; 890.; 1400.; 2900.; 4800.; 5100.; 5000.; 4700.; 3900.; 3200.; 2600.; 2100.; 1800.; 1500.; 1300. ] );
              ( [ "rps"; "hits"; "requests"; "api" ],
                "sum:trace.http.request.hits{service:api}.as_rate()",
                "req/s",
                [ 180.; 192.; 205.; 220.; 236.; 251.; 262.; 270.; 284.; 296.; 301.; 315.; 322.; 330.; 341.; 338.; 352.; 360.; 371.; 366.; 380.; 392.; 401.; 410. ] );
            ]
          in
          let _, query, unit, values =
            Option.value ~default:errors
              (Option.bind (Tool.text arguments "query") (fun asked ->
                   List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) metrics))
          in
          Ok (`Assoc [ ("query", `String query); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:5 values) ]));
    };
    {
      name = "search_logs";
      about = "Prod logs for the last hour; filter by service or substring.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Service or text, e.g. street" ];
      run =
        (fun arguments ->
          let logs =
            [
              ("09:41", "checkout", "error", "TypeError: Cannot read properties of undefined (reading 'street') at checkout.ts:88");
              ("09:40", "payments", "error", "SBP gateway responded 504 Gateway Timeout after 30000ms, order=1047");
              ("09:38", "push", "warn", "APNs: BadDeviceToken for 212 tokens, batch=ios-7731");
              ("09:35", "api", "info", "GET /v1/restaurants 200 84ms");
              ("09:31", "checkout", "error", "Order 1050 rejected: delivery address is empty");
              ("09:20", "payments", "warn", "Duplicate capture detected for order 1049 (KAI-113)");
              ("09:06", "payments", "error", "SBP gateway responded 504 Gateway Timeout after 30000ms, order=1044");
              ("08:58", "checkout", "error", "TypeError: Cannot read properties of undefined (reading 'street') at checkout.ts:88");
              ("08:46", "web", "info", "Deployed web 2.4.0-rc3 (dpl_7Hq2wR)");
            ]
          in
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
      fields = [ Tool.required "monitor_id" `Integer "Monitor id, e.g. 4101" ];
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

let pagerduty () =
  let incidents =
    [
      ("Q1KAI8C3", "[Datadog] Checkout: error rate > 5%", "checkout", "high", "08:57", "Igor");
      ("Q1KAI6F9", "[Sentry] S-881 TypeError in checkout.ts:88", "checkout", "high", "09:00", "Igor");
      ("Q1KAI7P2", "[Datadog] Payments: SBP p95 > 3s", "payments", "high", "09:05", "Igor");
      ("Q1KAI4B1", "[CloudWatch] RDS CPU > 80%", "api", "low", "09:16", "Igor");
      ("Q1KAI5D4", "[Datadog] Push: APNs delivery < 90%", "push", "low", "07:41", "Misha");
      ("Q1KAI3Z7", "Web: 5xx on /menu", "web", "high", "yesterday 21:15", "Igor");
      ("Q1KAI2X5", "Postgres: replica lag > 30s", "api", "low", "yesterday 03:10", "Misha");
    ]
  in
  let statuses =
    Hashtbl.of_seq
      (List.to_seq
         [
           ("Q1KAI8C3", "triggered");
           ("Q1KAI6F9", "triggered");
           ("Q1KAI7P2", "acknowledged");
           ("Q1KAI4B1", "triggered");
           ("Q1KAI5D4", "acknowledged");
           ("Q1KAI3Z7", "resolved");
           ("Q1KAI2X5", "resolved");
         ])
  in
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
      about = "Incidents in Kaiten services, newest first.";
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
                        [
                          ("Kaiten: backend", 1, "Igor", "16.11 10:00", "23.11 10:00");
                          ("Kaiten: backend", 2, "Misha", "16.11 10:00", "23.11 10:00");
                          ("Kaiten: mobile", 1, "Misha", "16.11 10:00", "23.11 10:00");
                          ("Kaiten: mobile", 2, "Igor", "16.11 10:00", "23.11 10:00");
                          ("Kaiten: release QA", 1, "Oleg", "18.11 09:00", "21.11 09:00");
                          ("Kaiten: escalation", 3, "Anya", "01.11 00:00", "01.12 00:00");
                        ]) );
               ]));
    };
    {
      name = "acknowledge_incident";
      about = "Acknowledge an incident.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Incident id, e.g. Q1KAI8C3" ];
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

let grafana () =
  [
    {
      Tool.name = "search_dashboards";
      about = "Grafana dashboards; filter by a substring of the title.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Part of the title" ];
      run =
        (fun arguments ->
          let dashboards =
            [
              ("kaiten-checkout", "Checkout: errors and latency", "Kaiten", [ "checkout"; "sre" ]);
              ("kaiten-payments", "Payments: SBP and cards", "Kaiten", [ "payments"; "sbp" ]);
              ("kaiten-api", "API: RED metrics", "Kaiten", [ "api"; "sre" ]);
              ("kaiten-push", "Push: APNs and FCM delivery", "Kaiten", [ "push"; "mobile" ]);
              ("kaiten-release", "Release 2.4: canary", "Releases", [ "release"; "2.4" ]);
              ("kaiten-k8s", "Prod cluster: nodes and pods", "Infrastructure", [ "kubernetes" ]);
              ("kaiten-business", "Orders and revenue", "Business", [ "orders" ]);
            ]
          in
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
      about = "A PromQL query over the last two hours in 10-minute steps. Understands orders, checkout 5xx and CPU.";
      access = Tool.Reads;
      fields = [ Tool.optional "expr" `String "For example: sum(rate(orders_created_total[5m]))" ];
      run =
        (fun arguments ->
          let orders = ([ "order" ], "sum(rate(orders_created_total[5m])) * 60", "orders/min", [ 42.; 48.; 55.; 61.; 66.; 52.; 38.; 35.; 37.; 40.; 43.; 45. ]) in
          let queries =
            [
              orders;
              ( [ "5xx"; "error"; "checkout" ],
                "sum(rate(http_requests_total{service=\"checkout\",code=~\"5..\"}[5m]))",
                "req/s",
                [ 0.1; 0.1; 0.2; 0.1; 0.2; 3.4; 4.1; 3.8; 3.6; 3.9; 3.2; 3.0 ] );
              ( [ "cpu" ],
                "sum(rate(container_cpu_usage_seconds_total{pod=~\"checkout-.*\"}[5m]))",
                "cores",
                [ 0.8; 0.9; 1.0; 1.1; 1.2; 1.9; 2.3; 2.2; 2.1; 2.4; 2.0; 1.9 ] );
            ]
          in
          let _, expr, unit, values =
            Option.value ~default:orders
              (Option.bind (Tool.text arguments "expr") (fun asked -> List.find_opt (fun (keys, _, _, _) -> List.exists (mentions asked) keys) queries))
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
                        [
                          ("ar-checkout-5xx", "Checkout 5xx > 1 req/s", "firing", "checkout", "5m");
                          ("ar-orders-drop", "Fewer than 40 orders per minute", "firing", "api", "10m");
                          ("ar-sbp-latency", "SBP p95 > 3 s", "firing", "payments", "5m");
                          ("ar-checkout-cpu", "Checkout CPU > 2 cores", "pending", "checkout", "15m");
                          ("ar-push-backlog", "Push queue > 5000", "pending", "push", "10m");
                          ("ar-web-lcp", "Web LCP > 2.5 s", "normal", "web", "30m");
                        ]) );
               ]));
    };
  ]

let kubernetes () =
  let deployments =
    [
      ("api", "7d9f8b6c5", "registry.kaiten.ru/api:2.4.0-rc3", "1h");
      ("checkout", "5c4b7f9d8", "registry.kaiten.ru/checkout:2.4.0-rc3", "1h");
      ("payments", "6f8d9c7b4", "registry.kaiten.ru/payments:2.3.7", "3d");
      ("push", "84b6c9d7f", "registry.kaiten.ru/push:2.3.9", "3d");
      ("web", "9b7c6d5f4", "registry.kaiten.ru/web:2.4.0-rc3", "1h");
      ("sbp-gateway", "78c5d4b9f", "registry.kaiten.ru/sbp-gateway:1.8.2", "12d");
    ]
  in
  let replicas = Hashtbl.of_seq (List.to_seq [ ("api", 4); ("checkout", 3); ("payments", 2); ("push", 2); ("web", 2); ("sbp-gateway", 1) ]) in
  let suffixes = [ "x7k2p"; "m4q9z"; "b8n3r"; "t2w6d"; "h5j1c"; "f9v4s"; "q3l8m"; "z6y2a" ] in
  let namespace = "kaiten-prod" in
  let pods (name, hash, _, age) =
    List.filteri (fun i _ -> i < Option.value ~default:0 (Hashtbl.find_opt replicas name)) suffixes
    |> List.mapi (fun i suffix ->
           let status, ready, restarts =
             match (name, i) with
             | "checkout", 1 -> ("CrashLoopBackOff", "0/1", 14)
             | "sbp-gateway", 0 -> ("Running", "1/1", 3)
             | _ -> ("Running", "1/1", 0)
           in
           (name, String.concat "-" [ name; hash; suffix ], status, ready, restarts, age, "node-" ^ string_of_int ((i mod 3) + 1)))
  in
  let deployment ((name, _, image, age) as found) =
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
      fields = [ Tool.required "name" `String "Pod name, e.g. checkout-5c4b7f9d8-m4q9z" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "name") (fun pod ->
              Option.to_result ~none:(Tool.unknown "pod" (`String pod))
                (Option.map
                   (fun (owner, _, _, _, _, _, _) ->
                     let lines =
                       match owner with
                       | "checkout" ->
                           [
                             "09:41:02 INFO  POST /v1/checkout order=1050";
                             "09:41:02 ERROR TypeError: Cannot read properties of undefined (reading 'street')";
                             "09:41:02 ERROR     at buildDelivery (src/checkout.ts:88:31)";
                             "09:41:02 ERROR     at placeOrder (src/checkout.ts:142:12)";
                             "09:41:03 FATAL unhandled rejection, exiting";
                           ]
                       | "sbp-gateway" | "payments" ->
                           [
                             "09:40:11 INFO  SBP createQr order=1047 amount=1340.00";
                             "09:40:41 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
                             "09:40:41 WARN  retry 1/3 order=1047";
                             "09:41:11 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
                           ]
                       | "push" -> [ "09:38:20 WARN  APNs BadDeviceToken x212"; "09:38:21 INFO  FCM sent 1840, failed 3" ]
                       | _ -> [ "09:41:00 INFO  GET /healthz 200 2ms"; "09:41:05 INFO  GET /v1/restaurants 200 84ms" ]
                     in
                     `Assoc [ ("pod", `String pod); ("lines", `List (List.map (fun line -> `String line) lines)) ])
                   (List.find_opt (fun (_, name, _, _, _, _, _) -> name = pod) (List.concat_map pods deployments)))));
    };
    {
      name = "deployments_scale";
      about = "Change the replica count of a deployment (0–8).";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "Deployment name, e.g. checkout"; Tool.required "replicas" `Integer "How many replicas" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "name") (fun name ->
              Result.bind (Tool.given_number arguments "replicas") (fun count ->
                  Result.bind
                    (Option.to_result ~none:(Tool.unknown "deployment" (`String name)) (List.find_opt (fun (n, _, _, _) -> n = name) deployments))
                    (fun found ->
                      if count < 0 || count > List.length suffixes then Error { Tool.code = "out_of_range"; id = `Int count; text = "The demo cluster allows 0 to 8 replicas" }
                      else (
                        Hashtbl.replace replicas name count;
                        Ok (deployment found))))));
    };
  ]

let postgres () =
  let orders =
    List.map
      (fun (id, user, total, status, payment, created) ->
        [
          ("id", `Int id);
          ("user_id", `Int user);
          ("total", `Int total);
          ("status", `String status);
          ("payment", `String payment);
          ("created_at", `String created);
        ])
      [
        (1041, 3, 1890, "delivered", "card", "2026-11-18 08:12");
        (1042, 5, 2450, "delivered", "sbp", "2026-11-18 08:20");
        (1043, 1, 990, "in_delivery", "card", "2026-11-18 08:41");
        (1044, 7, 3120, "failed", "sbp", "2026-11-18 08:57");
        (1045, 2, 1560, "failed", "card", "2026-11-18 08:58");
        (1046, 4, 2780, "paid", "sbp", "2026-11-18 09:03");
        (1047, 6, 1340, "failed", "sbp", "2026-11-18 09:06");
        (1048, 3, 2210, "cancelled", "card", "2026-11-18 09:12");
        (1049, 8, 4050, "paid", "card", "2026-11-18 09:20");
        (1050, 2, 1170, "failed", "card", "2026-11-18 09:31");
      ]
  in
  let users =
    List.map
      (fun (id, name, city, platform, address, created) ->
        [
          ("id", `Int id);
          ("name", `String name);
          ("city", `String city);
          ("platform", `String platform);
          ("address", `String address);
          ("created_at", `String created);
        ])
      [
        (1, "Maria Koroleva", "Moscow", "ios", "12 Tverskaya St", "2025-03-14");
        (2, "Dmitry Orlov", "Moscow", "android", "", "2026-11-17");
        (3, "Alina Safina", "Kazan", "ios", "5 Baumana St", "2024-09-02");
        (4, "Pavel Gromov", "Saint Petersburg", "web", "88 Nevsky Ave", "2025-06-21");
        (5, "Ekaterina Lis", "Moscow", "android", "41 Leninsky Ave", "2025-12-30");
        (6, "Timur Akhmetov", "Kazan", "ios", "3 Pushkina St", "2026-02-11");
        (7, "Olga Belova", "Saint Petersburg", "android", "20 Rubinshteyna St", "2026-08-05");
        (8, "Nikita Zuev", "Moscow", "web", "7 Tsvetnoy Blvd", "2026-10-19");
      ]
  in
  let tables = [ ("orders", orders); ("users", users) ] in
  [
    {
      Tool.name = "list_tables";
      about = "Tables of the kaiten database (read-only).";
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
                        (fun (name, rows) ->
                          `Assoc
                            [
                              ("name", `String name);
                              ("rows", `Int (List.length rows));
                              ("columns", `List (List.map (fun (column, _) -> `String column) (Option.value ~default:[] (List.nth_opt rows 0))));
                            ])
                        tables) );
               ]));
    };
    {
      name = "query";
      about =
        "Read-only. Understands: SELECT * FROM orders|users [LIMIT n]; SELECT * FROM orders WHERE status = '…'; SELECT status, count(*) FROM orders GROUP BY status; SELECT count(*) FROM orders|users.";
      access = Tool.Reads;
      fields = [ Tool.required "sql" `String "SQL query" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "sql") (fun sql ->
              let words =
                String.lowercase_ascii sql
                |> String.map (fun c -> match c with '\n' | '\t' | '\r' | ';' -> ' ' | other -> other)
                |> String.split_on_char ' '
                |> List.filter (fun word -> word <> "")
              in
              let table name = Option.to_result ~none:(Tool.unknown "table" (`String name)) (List.assoc_opt name tables) in
              let answer columns rows =
                `Assoc
                  [
                    ("columns", `List (List.map (fun column -> `String column) columns));
                    ("rows", `List (List.map (fun row -> `Assoc row) rows));
                    ("rowCount", `Int (List.length rows));
                  ]
              in
              let everything rows = answer (List.map fst (Option.value ~default:[] (List.nth_opt rows 0))) rows in
              let count rows = answer [ "count" ] [ [ ("count", `Int (List.length rows)) ] ] in
              match words with
              | [ "select"; "*"; "from"; name ] -> Result.map everything (table name)
              | [ "select"; "*"; "from"; name; "limit"; n ] ->
                  Result.bind (table name) (fun rows ->
                      Option.to_result ~none:{ Tool.code = "invalid_limit"; id = `String n; text = "LIMIT must be a number" }
                        (Option.map (fun n -> everything (List.filteri (fun i _ -> i < n) rows)) (int_of_string_opt n)))
              | [ "select"; "*"; "from"; "orders"; "where"; "status"; "="; quoted ] ->
                  let wanted = String.concat "" (String.split_on_char '\'' quoted) in
                  Ok
                    (answer
                       (List.map fst (List.hd orders))
                       (List.filter (fun row -> List.assoc_opt "status" row = Some (`String wanted)) orders))
              | [ "select"; "status,"; "count(*)"; "from"; "orders"; "group"; "by"; "status" ] ->
                  let statuses = List.sort_uniq compare (List.filter_map (fun row -> List.assoc_opt "status" row) orders) in
                  Ok
                    (answer [ "status"; "count" ]
                       (List.map
                          (fun status -> [ ("status", status); ("count", `Int (List.length (List.filter (fun row -> List.assoc_opt "status" row = Some status) orders))) ])
                          statuses))
              | [ "select"; "count(*)"; "from"; name ] -> Result.map count (table name)
              | "select" :: _ -> Error { Tool.code = "unsupported_query"; id = `String sql; text = "The demo database only understands the queries listed in the tool description" }
              | _ -> Error { Tool.code = "read_only"; id = `String sql; text = "Read-only: only SELECT queries are allowed" }));
    };
  ]

let stripe () =
  let intents =
    [
      ("pi_3QKa1041", 189000, "Maria Koroleva", "Order #1041", "succeeded", "");
      ("pi_3QKa1042", 245000, "Ekaterina Lis", "Order #1042", "succeeded", "");
      ("pi_3QKa1043", 99000, "Maria Koroleva", "Order #1043", "processing", "");
      ("pi_3QKa1044", 312000, "Olga Belova", "Order #1044", "requires_payment_method", "sbp_gateway_timeout: the SBP gateway did not respond within 30 s (504)");
      ("pi_3QKa1046", 278000, "Pavel Gromov", "Order #1046", "succeeded", "");
      ("pi_3QKa1047", 134000, "Timur Akhmetov", "Order #1047", "requires_payment_method", "sbp_gateway_timeout: the SBP gateway did not respond within 30 s (504)");
      ("pi_3QKa1049", 405000, "Nikita Zuev", "Order #1049", "succeeded", "");
      ("pi_3QKb1049", 405000, "Nikita Zuev", "Order #1049 (duplicate charge, KAI-113)", "succeeded", "");
      ("pi_3QKa1050", 117000, "Dmitry Orlov", "Order #1050", "canceled", "");
    ]
  in
  let refunded = Hashtbl.create 8 in
  let refunds = ref 0 in
  let intent (id, amount, customer, description, status, error) =
    `Assoc
      [
        ("id", `String id);
        ("amount", `Int amount);
        ("amount_refunded", `Int (Option.value ~default:0 (Hashtbl.find_opt refunded id)));
        ("currency", `String "rub");
        ("status", `String status);
        ("customer", `String customer);
        ("description", `String description);
        ("error", `String error);
      ]
  in
  [
    {
      Tool.name = "retrieve_balance";
      about = "Kaiten account balance in kopecks.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          let back = Hashtbl.fold (fun _ amount sum -> sum + amount) refunded 0 in
          Ok (`Assoc [ ("available", `Int (4_812_300_00 - back)); ("pending", `Int 1_244_000_00); ("currency", `String "rub") ]));
    };
    {
      name = "list_payment_intents";
      about = "Today's payments, amounts in kopecks.";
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
        [ Tool.required "payment_intent" `String "Payment id, e.g. pi_3QKb1049"; Tool.optional "amount" `Integer "Amount in kopecks, the remainder by default" ];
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
                             ("currency", `String "rub");
                             ("status", `String "succeeded");
                             ("created", `String (clock ()));
                           ])
                  | "succeeded" when left = 0 -> Error { Tool.code = "already_refunded"; id = `String id; text = "Payment " ^ id ^ " is already fully refunded" }
                  | "succeeded" -> Error { Tool.code = "out_of_range"; id = `String id; text = Printf.sprintf "You can refund 1 to %d kopecks" left }
                  | other -> Error { Tool.code = "not_refundable"; id = `String id; text = "Payment is " ^ other ^ ", nothing to refund" })));
    };
  ]

let aws () =
  let instances =
    [
      ("i-0a1f3c9e2b7d40001", "kaiten-eks-node-1", "m6i.xlarge", "eu-central-1a", 71);
      ("i-0b2e4d0f3c8a50002", "kaiten-eks-node-2", "m6i.xlarge", "eu-central-1b", 64);
      ("i-0c3d5e1a4d9b60003", "kaiten-eks-node-3", "m6i.xlarge", "eu-central-1c", 58);
      ("i-0d4e6f2b5e0c70004", "kaiten-ci-runner", "c6i.2xlarge", "eu-central-1a", 37);
      ("i-0e5f7a3c6f1d80005", "kaiten-bastion", "t3.micro", "eu-central-1a", 2);
      ("i-0f6a8b4d7a2e90006", "kaiten-sbp-proxy-standby", "t3.small", "eu-central-1b", 0);
    ]
  in
  let states = Hashtbl.of_seq (List.to_seq [ ("i-0f6a8b4d7a2e90006", "stopped") ]) in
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
      about = "CloudWatch alarms firing in eu-central-1.";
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
                        [
                          ("kaiten-prod-checkout-5xx", "ALARM", "AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "> 50 in 5 min", "08:56");
                          ("kaiten-prod-sbp-latency", "ALARM", "Kaiten/Payments", "SbpLatencyP95", "> 3000 ms", "09:04");
                          ("kaiten-prod-rds-cpu", "ALARM", "AWS/RDS", "CPUUtilization", "> 80%", "09:15");
                          ("kaiten-prod-sqs-push-backlog", "ALARM", "AWS/SQS", "ApproximateNumberOfMessagesVisible", "> 5000", "07:40");
                          ("kaiten-prod-lambda-receipts-errors", "INSUFFICIENT_DATA", "AWS/Lambda", "Errors", "> 5", "09:30");
                        ]) );
               ]));
    };
    {
      name = "get_metric_data";
      about = "A CloudWatch metric over two hours in 10-minute steps: RDS CPU, load balancer 5xx or the push queue.";
      access = Tool.Reads;
      fields = [ Tool.optional "metric" `String "CPUUtilization, HTTPCode_Target_5XX_Count or ApproximateNumberOfMessagesVisible" ];
      run =
        (fun arguments ->
          let cpu = ([ "cpu" ], "AWS/RDS", "CPUUtilization", "Percent", [ 34.; 36.; 41.; 44.; 47.; 63.; 78.; 84.; 86.; 82.; 79.; 77. ]) in
          let metrics =
            [
              cpu;
              ([ "5xx"; "http" ], "AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "Count", [ 3.; 2.; 4.; 3.; 5.; 212.; 268.; 241.; 230.; 251.; 204.; 190. ]);
              ( [ "queue"; "sqs"; "messages"; "push" ],
                "AWS/SQS",
                "ApproximateNumberOfMessagesVisible",
                "Count",
                [ 1200.; 2400.; 4100.; 5600.; 6300.; 6900.; 7200.; 6800.; 6100.; 5900.; 5400.; 5200. ] );
            ]
          in
          let _, namespace, metric, unit, values =
            Option.value ~default:cpu
              (Option.bind (Tool.text arguments "metric") (fun asked -> List.find_opt (fun (keys, _, _, _, _) -> List.exists (mentions asked) keys) metrics))
          in
          Ok
            (`Assoc
               [ ("namespace", `String namespace); ("metric", `String metric); ("unit", `String unit); ("points", series ~start:(8, 0) ~step:10 values) ]));
    };
    {
      name = "describe_instances";
      about = "EC2 instances in the kaiten-prod account.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("instances", `List (List.map instance instances)) ]));
    };
    {
      name = "start_instances";
      about = "Start a stopped instance.";
      access = Tool.Changes;
      fields = [ Tool.required "instance_id" `String "Instance id, e.g. i-0f6a8b4d7a2e90006" ];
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

let cloudflare () =
  let zones =
    [
      ("023e105f4ecef8ad9ca31a8372d0c353", "kaiten.ru", "Business", 1_840_000, 2_310);
      ("1a2b3c4d5e6f708192a3b4c5d6e7f801", "kaiten.app", "Pro", 612_000, 410);
      ("2b3c4d5e6f708192a3b4c5d6e7f80912", "kaitenpay.ru", "Business", 96_000, 1_120);
      ("3c4d5e6f708192a3b4c5d6e7f8091223", "kaiten-promo.ru", "Free", 48_000, 35);
      ("4d5e6f708192a3b4c5d6e7f809122334", "kaiten.dev", "Free", 3_200, 4);
    ]
  in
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
  [
    {
      Tool.name = "zones_list";
      about = "Zones of the Kaiten account with traffic for the last day.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("zones", `List (List.map zone zones)) ]));
    };
    {
      name = "get_zone_analytics";
      about = "Zone requests and 5xx over two hours in 10-minute steps.";
      access = Tool.Reads;
      fields = [ Tool.optional "zone" `String "Domain, kaiten.ru by default" ];
      run =
        (fun arguments ->
          let name = Option.value ~default:"kaiten.ru" (Tool.text arguments "zone") in
          Option.to_result ~none:(Tool.unknown "zone" (`String name))
            (Option.map
               (fun (_, _, _, requests, _) ->
                 let scale = float_of_int requests /. 1_840_000. in
                 let scaled values = List.map (fun value -> Float.round (value *. scale)) values in
                 `Assoc
                   [
                     ("zone", `String name);
                     ("requests", series ~start:(8, 0) ~step:10 (scaled [ 9800.; 11200.; 12900.; 14100.; 15300.; 14800.; 13900.; 13600.; 14200.; 14900.; 15600.; 16100. ]));
                     ("errors", series ~start:(8, 0) ~step:10 (scaled [ 12.; 9.; 14.; 11.; 15.; 640.; 810.; 760.; 720.; 790.; 650.; 610. ]));
                   ])
               (List.find_opt (fun (_, n, _, _, _) -> n = name) zones)));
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
                        [
                          ("geo-redirect", "kaiten.ru/*", 1_210_000, 14, "3 days ago");
                          ("menu-cache", "api.kaiten.ru/v1/restaurants*", 402_000, 2, "yesterday 18:10");
                          ("sbp-webhook-relay", "kaitenpay.ru/sbp/*", 38_000, 1_870, "09:12");
                          ("promo-ab", "kaiten-promo.ru/*", 48_000, 0, "yesterday 12:30");
                          ("onboarding-flags", "kaiten.app/onboarding*", 96_000, 31, "yesterday 17:40");
                        ]) );
               ]));
    };
    {
      name = "purge_cache";
      about = "Purge a zone's cache entirely or for one path.";
      access = Tool.Changes;
      fields = [ Tool.required "zone" `String "Domain, e.g. kaiten.ru"; Tool.optional "path" `String "Path, e.g. /menu; without it, the whole cache" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given arguments "zone") (fun name ->
              Option.to_result ~none:(Tool.unknown "zone" (`String name))
                (Option.map
                   (fun found ->
                     Hashtbl.replace purged name (clock ());
                     `Assoc [ ("zone", zone found); ("purged", `String (Option.value ~default:"everything" (Tool.text arguments "path"))) ])
                   (List.find_opt (fun (_, n, _, _, _) -> n = name) zones))));
    };
  ]

let actions () =
  let runs =
    [
      (7101, "CI", "feat/onboarding-screens", Some 215, "pull_request", "Lena", 512, "09:24");
      (7099, "CI", "fix/ios-push", Some 216, "pull_request", "Misha", 0, "09:42");
      (7102, "iOS build", "fix/ios-push", Some 216, "pull_request", "Misha", 0, "09:43");
      (7100, "CI", "fix/sbp-payments", Some 212, "pull_request", "Igor", 468, "09:03");
      (7098, "Deploy prod", "main", None, "push", "Igor", 655, "08:44");
      (7096, "CI", "main", None, "push", "Igor", 431, "08:38");
      (7097, "E2E nightly", "main", None, "schedule", "github-actions", 1430, "03:00");
      (7095, "CI", "feat/reorder", Some 214, "pull_request", "Misha", 96, "yesterday 16:20");
    ]
  in
  let run_states =
    Hashtbl.of_seq
      (List.to_seq
         [ (7101, `Failure); (7099, `In_progress); (7102, `Queued); (7100, `Success); (7098, `Success); (7096, `Success); (7097, `Failure); (7095, `Cancelled) ])
  in
  let jobs =
    [
      (71011, 7101, "lint", 48); (71012, 7101, "unit", 131); (71013, 7101, "e2e", 512); (71014, 7101, "build", 204);
      (70991, 7099, "lint", 45); (70992, 7099, "unit", 0); (70993, 7099, "e2e", 0);
      (71021, 7102, "xcodebuild", 0);
      (71001, 7100, "lint", 51); (71002, 7100, "unit", 140); (71003, 7100, "e2e", 468);
      (70981, 7098, "build", 210); (70982, 7098, "deploy", 445);
      (70971, 7097, "e2e-full", 1430);
      (70951, 7095, "lint", 96);
    ]
  in
  let job_states =
    Hashtbl.of_seq
      (List.to_seq
         [
           (71011, `Success); (71012, `Success); (71013, `Failed_at "Playwright: onboarding"); (71014, `Success);
           (70991, `Success); (70992, `In_progress); (70993, `Queued);
           (71021, `Queued);
           (71001, `Success); (71002, `Success); (71003, `Success);
           (70981, `Success); (70982, `Success);
           (70971, `Failed_at "Playwright: SBP payment");
           (70951, `Success);
         ])
  in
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
      about = "GitHub Actions runs in kaiten/app, newest first.";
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
      fields = [ Tool.required "run_id" `Integer "Run id, e.g. 7101" ];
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
      fields = [ Tool.required "job_id" `Integer "Job id, e.g. 71013" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "job_id") (fun id ->
              Option.to_result ~none:(Tool.unknown "job" (`Int id))
                (Option.map
                   (fun (_, _, name, _) ->
                     let lines =
                       match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
                       | `Failed_at "Playwright: onboarding" ->
                           [
                             "Running 24 tests using 4 workers";
                             "✓ catalog › filter by cuisine (2.1s)";
                             "✘ onboarding › address step is shown before catalog (30.0s)";
                             "Error: locator('[data-test=address-input]') not visible: timeout 30000ms";
                             "The new-onboarding flag is off in the test environment, so the old onboarding was shown";
                             "1 failed, 23 passed (4m 12s)";
                           ]
                       | `Failed_at step ->
                           [ "Running " ^ step; "✘ payments › SBP QR is paid (30.0s)"; "Error: SBP sandbox responded 504 Gateway Timeout"; "1 failed, 61 passed" ]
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

let launchdarkly () =
  let flags =
    [
      ("new-onboarding", "New onboarding: screens 1–3", "Lena", "KAI-105", "New onboarding screens with the address step before the catalog.");
      ("checkout-v2", "New checkout 2.4", "Igor", "KAI-111", "Kill switch for the new checkout: turning it off brings back the old address form.");
      ("sbp-payments", "SBP payments", "Igor", "KAI-104", "Show SBP among the payment methods.");
      ("ios-push-v2", "Push notifications via the new APNs key", "Misha", "KAI-108", "Send iOS push notifications with the new key and tokens.");
      ("address-autodetect", "Address auto-detection", "Lena", "KAI-112", "Fill in the address from geolocation at the address step.");
      ("reorder-one-tap", "One-tap reorder", "Misha", "KAI-109", "A \"Reorder\" button in the order history.");
    ]
  in
  let states =
    Hashtbl.of_seq
      (List.to_seq
         [
           ("new-onboarding", (`On, 20, "yesterday 17:40"));
           ("checkout-v2", (`On, 100, "08:46"));
           ("sbp-payments", (`On, 50, "08:30"));
           ("ios-push-v2", (`On, 10, "yesterday 15:05"));
           ("address-autodetect", (`Off, 0, "3 days ago"));
           ("reorder-one-tap", (`Off, 0, "a week ago"));
         ])
  in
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
      about = "Flags of the kaiten project in the production environment.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("flags", `List (List.map (fun found -> `Assoc (flag found)) flags)) ]));
    };
    {
      name = "get-feature-flag";
      about = "One flag with its description.";
      access = Tool.Reads;
      fields = [ Tool.required "flagKey" `String "Flag key, e.g. new-onboarding" ];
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

let posthog () =
  let funnel steps =
    let first = Option.fold ~none:1 ~some:(fun (_, count) -> max 1 count) (List.nth_opt steps 0) in
    `List
      (List.map
         (fun (name, count) ->
           `Assoc [ ("name", `String name); ("count", `Int count); ("conversion", `Float (Float.round (float_of_int count *. 1000. /. float_of_int first) /. 10.)) ])
         steps)
  in
  let insights =
    [
      ( 301,
        "Onboarding funnel",
        "All users over 7 days: 8 of 12 interviewees dropped off at the address step, and the data shows the same.",
        "yesterday",
        `Funnel
          [
            ("Opened the app", 12400);
            ("Welcome screen", 11200);
            ("Address step", 9800);
            ("Catalog", 3900);
            ("Cart", 2100);
            ("Payment", 1500);
            ("Order placed", 1320);
          ] );
      ( 302,
        "new-onboarding: path to the first order",
        "Only users with the new-onboarding flag (20% rollout).",
        "today 09:00",
        `Funnel [ ("New onboarding shown", 2480); ("Address step", 2290); ("Catalog", 1240); ("First order", 610) ] );
      ( 303,
        "Orders by hour (yesterday)",
        "Peaks at lunch and in the evening.",
        "today 00:05",
        `Trend
          (series ~start:(0, 0) ~step:60
             [ 12.; 6.; 3.; 2.; 2.; 4.; 18.; 46.; 88.; 120.; 140.; 210.; 380.; 420.; 300.; 190.; 170.; 260.; 520.; 640.; 590.; 410.; 220.; 90. ]) );
      ( 304,
        "Client-side checkout errors",
        "The checkout_error event; rising since 08:50 after the 2.4-rc3 rollout.",
        "09:45",
        `Trend (series ~start:(8, 0) ~step:10 [ 3.; 4.; 2.; 5.; 4.; 96.; 140.; 131.; 122.; 118.; 109.; 101. ]) );
      ( 305,
        "Active users now",
        "Unique users over 10 minutes.",
        "09:50",
        `Trend (series ~start:(8, 0) ~step:10 [ 3100.; 3400.; 3900.; 4300.; 4800.; 4600.; 4200.; 4100.; 4300.; 4500.; 4700.; 4900. ]) );
    ]
  in
  let summary (id, name, description, updated, shape) =
    [
      ("id", `Int id);
      ("name", `String name);
      ("kind", `String (match shape with `Funnel _ -> "funnel" | `Trend _ -> "trend"));
      ("description", `String description);
      ("updated", `String updated);
    ]
  in
  [
    {
      Tool.name = "insights-get-all";
      about = "Saved insights of the Kaiten project.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("insights", `List (List.map (fun insight -> `Assoc (summary insight)) insights)) ]));
    };
    {
      name = "insight-get";
      about = "Insight data: trend points or funnel steps.";
      access = Tool.Reads;
      fields = [ Tool.required "insightId" `Integer "Insight id, e.g. 301" ];
      run =
        (fun arguments ->
          Result.bind (Tool.given_number arguments "insightId") (fun id ->
              Option.to_result ~none:(Tool.unknown "insight" (`Int id))
                (Option.map
                   (fun ((_, _, _, _, shape) as insight) ->
                     `Assoc (summary insight @ [ (match shape with `Funnel steps -> ("steps", funnel steps) | `Trend points -> ("points", points)) ]))
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) insights))));
    };
  ]

let docker () =
  let containers =
    [
      ("a1f3c9e2b7d4", "kaiten-api", "kaiten/api:dev", "0.0.0.0:8080->8080/tcp");
      ("b2e4d0f3c8a5", "kaiten-checkout", "kaiten/checkout:dev", "0.0.0.0:8081->8081/tcp");
      ("c3d5e1a4d9b6", "kaiten-payments", "kaiten/payments:dev", "0.0.0.0:8082->8082/tcp");
      ("d4e6f2b5e0c7", "kaiten-push", "kaiten/push:dev", "0.0.0.0:8083->8083/tcp");
      ("e5f7a3c6f1d8", "kaiten-web", "kaiten/web:dev", "0.0.0.0:3000->3000/tcp");
      ("f6a8b4d7a2e9", "sbp-mock", "kaiten/sbp-mock:1.2", "0.0.0.0:9090->9090/tcp");
      ("a7b9c5e8b3f0", "postgres", "postgres:16", "0.0.0.0:5432->5432/tcp");
      ("b8c0d6f9c4a1", "redis", "redis:7-alpine", "0.0.0.0:6379->6379/tcp");
    ]
  in
  let states =
    Hashtbl.of_seq (List.to_seq [ ("b2e4d0f3c8a5", `Exited (1, "3 minutes ago")); ("e5f7a3c6f1d8", `Up "40 minutes") ])
  in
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
      about = "Containers of Kaiten's local docker compose.";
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
                        [
                          ("sha256:3f9a1c", "kaiten/api", "dev", "212MB", "2 hours ago");
                          ("sha256:7b2e4d", "kaiten/checkout", "dev", "188MB", "2 hours ago");
                          ("sha256:9c4f6e", "kaiten/payments", "dev", "176MB", "yesterday");
                          ("sha256:1d5a7b", "kaiten/push", "dev", "143MB", "3 days ago");
                          ("sha256:4e6b8c", "kaiten/web", "dev", "96MB", "40 minutes ago");
                          ("sha256:6f7c9d", "kaiten/sbp-mock", "1.2", "54MB", "2 weeks ago");
                          ("sha256:8a8d0e", "postgres", "16", "432MB", "a month ago");
                          ("sha256:0b9e1f", "redis", "7-alpine", "41MB", "a month ago");
                        ]) );
               ]));
    };
    {
      name = "fetch_container_logs";
      about = "Latest lines of a container log.";
      access = Tool.Reads;
      fields = [ Tool.required "container_id" `String "Id or name, e.g. kaiten-checkout" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, name, _, _) ->
              let lines =
                match name with
                | "kaiten-checkout" ->
                    [
                      "listening on :8081";
                      "POST /v1/checkout user=2 address=\"\"";
                      "TypeError: Cannot read properties of undefined (reading 'street')";
                      "    at buildDelivery (src/checkout.ts:88:31)";
                      "process exited with code 1";
                    ]
                | "sbp-mock" -> [ "sbp-mock 1.2: mode=slow, delay=30000ms (reproducing KAI-104)"; "POST /qr -> 504 after 30000ms" ]
                | "kaiten-push" -> [ "APNs sandbox: BadDeviceToken (KAI-108)"; "FCM: sent 12" ]
                | "postgres" -> [ "database system is ready to accept connections" ]
                | _ -> [ "listening"; "GET /healthz 200" ]
              in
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

let servers : (string * (unit -> Tool.failure Tool.t list)) list =
  [
    ("gitlab", gitlab);
    ("vercel", vercel);
    ("datadog", datadog);
    ("pagerduty", pagerduty);
    ("grafana", grafana);
    ("kubernetes", kubernetes);
    ("postgres", postgres);
    ("stripe", stripe);
    ("aws", aws);
    ("cloudflare", cloudflare);
    ("actions", actions);
    ("launchdarkly", launchdarkly);
    ("posthog", posthog);
    ("docker", docker);
  ]
