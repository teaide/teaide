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
  let fold s =
    let b = Bytes.of_string (String.lowercase_ascii s) in
    Bytes.iteri
      (fun i c ->
        let next = if i + 1 < Bytes.length b then Char.code (Bytes.get b (i + 1)) else 0 in
        match (Char.code c, next) with
        | 0xD0, n when n >= 0x90 && n <= 0x9F -> Bytes.set b (i + 1) (Char.chr (n + 0x20))
        | 0xD0, n when n >= 0xA0 && n <= 0xAF ->
            Bytes.set b i '\xD1';
            Bytes.set b (i + 1) (Char.chr (n - 0x20))
        | 0xD0, 0x81 ->
            Bytes.set b i '\xD1';
            Bytes.set b (i + 1) '\x91'
        | _ -> ())
      b;
    Bytes.to_string b
  in
  let text = fold text and word = fold word in
  let n = String.length word in
  let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
  at 0

let integer arguments key =
  Option.to_result ~none:("Нужен числовой аргумент " ^ key)
    (match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None)

let gitlab () =
  let merge_requests =
    [
      (42, "Флаг new-onboarding в конфиге web", "Миша", "opened", "infra/onboarding-flag", "KAI-105");
      (41, "Helm: лимиты памяти и readiness для checkout", "Игорь", "opened", "infra/checkout-limits", "KAI-111");
      (40, "Terraform: резервный шлюз СБП", "Игорь", "opened", "infra/sbp-fallback", "KAI-104");
      (39, "Алерт Datadog на error rate checkout", "Олег", "merged", "infra/checkout-alert", "KAI-111");
      (38, "APNs: новый ключ для пушей", "Миша", "opened", "infra/apns-key", "KAI-108");
      (36, "Канареечный выкат 2.4 на 10% трафика", "Игорь", "merged", "infra/canary-2.4", "KAI-101");
    ]
  in
  let pipelines =
    ref
      [
        (9814, "infra/apns-key", "running", "plan", 95, "Миша", "09:40");
        (9813, "infra/checkout-limits", "failed", "deploy-staging", 412, "Игорь", "09:31");
        (9812, "infra/onboarding-flag", "success", "deploy-staging", 380, "Миша", "09:18");
        (9811, "infra/sbp-fallback", "success", "plan", 230, "Игорь", "09:05");
        (9810, "main", "success", "deploy-prod", 655, "Игорь", "08:44");
        (9809, "infra/checkout-alert", "success", "deploy-prod", 298, "Олег", "08:20");
        (9808, "infra/canary-2.4", "success", "deploy-prod", 512, "Игорь", "вчера 19:02");
        (9807, "main", "canceled", "deploy-prod", 41, "Игорь", "вчера 18:40");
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
      about = "Merge request'ы репозитория kaiten/infra (Helm, Terraform).";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "opened, merged или all" ];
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
      about = "Пайплайны kaiten/infra, новые сначала.";
      access = Tool.Reads;
      fields = [ Tool.optional "ref" `String "Ветка, например main" ];
      run =
        (fun arguments ->
          let keeps (_, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "ref") in
          Ok (`Assoc [ ("pipelines", `List (List.map pipeline (List.filter keeps !pipelines))) ]));
    };
    {
      name = "retry_pipeline";
      about = "Перезапустить упавшие и отменённые джобы пайплайна.";
      access = Tool.Changes;
      fields = [ Tool.required "pipeline_id" `Integer "Id пайплайна, например 9813" ];
      run =
        (fun arguments ->
          Result.bind (integer arguments "pipeline_id") (fun id ->
              Option.to_result ~none:("Нет пайплайна " ^ string_of_int id)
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
        ("dpl_4Dj8sK", "kaiten-web", "BUILDING", "preview", "fix/ios-push", "Фикс пушей на iOS 18 (#216)", "Миша", "09:41");
        ("dpl_6Fp1aZ", "kaiten-web", "ERROR", "preview", "feat/onboarding-screens", "Онбординг: экраны 1–3 (#215)", "Лена", "09:22");
        ("dpl_5Ek9mQ", "kaiten-web", "READY", "preview", "fix/sbp-payments", "СБП: оплата и возвраты (#212)", "Игорь", "09:02");
        ("dpl_7Hq2wR", "kaiten-web", "READY", "production", "main", "Релиз 2.4-rc3: новый checkout", "Игорь", "08:46");
        ("dpl_3Ci7tY", "kaiten-web", "READY", "production", "main", "Фильтр по кухне (#209)", "Игорь", "вчера 18:10");
        ("dpl_2Bh6uP", "kaiten-landing", "READY", "production", "main", "Баннер пятничного промо", "Аня", "вчера 12:30");
        ("dpl_1Ag5vN", "kaiten-landing", "CANCELED", "preview", "promo-copy", "Тексты промо", "Аня", "вчера 11:05");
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
    Result.bind (Tool.needed arguments "deploymentId") (fun id ->
        Option.to_result ~none:("Нет деплоя " ^ id) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) !deployments))
  in
  [
    {
      Tool.name = "list_deployments";
      about = "Деплои проектов команды Кайтен, новые сначала.";
      access = Tool.Reads;
      fields = [ Tool.optional "projectId" `String "kaiten-web или kaiten-landing" ];
      run =
        (fun arguments ->
          let keeps (_, project, _, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = project) (Tool.text arguments "projectId") in
          Ok (`Assoc [ ("deployments", `List (List.map deployment (List.filter keeps !deployments))) ]));
    };
    {
      name = "get_deployment_build_logs";
      about = "Лог сборки деплоя.";
      access = Tool.Reads;
      fields = [ Tool.required "deploymentId" `String "Id деплоя, например dpl_6Fp1aZ" ];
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
                | "CANCELED" -> [ "Build canceled by Аня" ]
                | _ -> [ "Compiled successfully in 48s"; "Deployment completed" ]
              in
              `Assoc [ ("deployment", `String id); ("lines", `List (List.map (fun line -> `String line) (start @ rest))) ])
            (found arguments));
    };
    {
      name = "redeploy";
      about = "Пересобрать и выкатить деплой заново с тем же коммитом.";
      access = Tool.Changes;
      fields = [ Tool.required "deploymentId" `String "Id деплоя" ];
      run =
        (fun arguments ->
          Result.map
            (fun (_, project, _, target, branch, commit, _, _) ->
              let fresh = ("dpl_r" ^ string_of_int (List.length !deployments) ^ "Xk", project, "BUILDING", target, branch, commit, "Вы", clock ()) in
              deployments := fresh :: !deployments;
              deployment fresh)
            (found arguments));
    };
  ]

let datadog () =
  let monitors =
    [
      (4101, "Checkout: error rate > 5%", "checkout", "sum(last_5m):errors{service:checkout} / hits{service:checkout} > 0.05", "P1", "08:56");
      (4107, "Checkout: заказы без адреса", "checkout", "logs(\"reading 'street'\").index(\"*\").rollup(\"count\").last(\"5m\") > 50", "P2", "08:58");
      (4102, "Payments: SBP p95 > 3s", "payments", "p95(last_10m):sbp.request.duration{env:prod} > 3000", "P2", "09:04");
      (4103, "Push: доставка APNs < 90%", "push", "avg(last_15m):push.delivered{platform:ios} / push.sent{platform:ios} < 0.9", "P3", "07:40");
      (4104, "API: 5xx > 1%", "api", "sum(last_5m):http.5xx{service:api} / http.requests{service:api} > 0.01", "P2", "вчера 21:15");
      (4105, "Web: LCP p75 > 2.5s", "web", "p75(last_30m):rum.lcp{service:web} > 2500", "P3", "2 дня назад");
      (4106, "Postgres: отставание реплики > 30s", "api", "max(last_5m):postgresql.replication_delay{env:prod} > 30", "P2", "вчера 03:10");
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
      about = "Мониторы Datadog со статусом.";
      access = Tool.Reads;
      fields = [ Tool.optional "service" `String "checkout, payments, push, api или web" ];
      run =
        (fun arguments ->
          let keeps (_, _, service, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = service) (Tool.text arguments "service") in
          Ok (`Assoc [ ("monitors", `List (List.map monitor (List.filter keeps monitors))) ]));
    };
    {
      name = "query_metrics";
      about = "Метрика за последние два часа с шагом 5 минут. Понимает error rate checkout, задержку СБП и RPS api.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Например: sum:trace.http.errors{service:checkout}" ];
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
      about = "Логи prod за последний час; фильтр по сервису или подстроке.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Сервис или текст, например street" ];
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
      about = "Заглушить монитор, пока чиним.";
      access = Tool.Changes;
      fields = [ Tool.required "monitor_id" `Integer "Id монитора, например 4101" ];
      run =
        (fun arguments ->
          Result.bind (integer arguments "monitor_id") (fun id ->
              Option.to_result ~none:("Нет монитора " ^ string_of_int id)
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
      ("Q1KAI8C3", "[Datadog] Checkout: error rate > 5%", "checkout", "high", "08:57", "Игорь");
      ("Q1KAI6F9", "[Sentry] S-881 TypeError в checkout.ts:88", "checkout", "high", "09:00", "Игорь");
      ("Q1KAI7P2", "[Datadog] Payments: SBP p95 > 3s", "payments", "high", "09:05", "Игорь");
      ("Q1KAI4B1", "[CloudWatch] RDS CPU > 80%", "api", "low", "09:16", "Игорь");
      ("Q1KAI5D4", "[Datadog] Push: доставка APNs < 90%", "push", "low", "07:41", "Миша");
      ("Q1KAI3Z7", "Web: 5xx на /menu", "web", "high", "вчера 21:15", "Игорь");
      ("Q1KAI2X5", "Postgres: отставание реплики > 30s", "api", "low", "вчера 03:10", "Миша");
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
    Result.bind (Tool.needed arguments "incident_id") (fun id ->
        Result.bind
          (Option.to_result ~none:("Нет инцидента " ^ id) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) incidents))
          (fun found ->
            match status id with
            | "resolved" -> Error ("Инцидент " ^ id ^ " уже решён")
            | _ ->
                Hashtbl.replace statuses id target;
                Ok (incident found)))
  in
  [
    {
      Tool.name = "list_incidents";
      about = "Инциденты сервисов Кайтена, новые сначала.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "triggered, acknowledged или resolved" ];
      run =
        (fun arguments ->
          let keeps (id, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status id) (Tool.text arguments "status") in
          Ok (`Assoc [ ("incidents", `List (List.map incident (List.filter keeps incidents))) ]));
    };
    {
      name = "list_oncalls";
      about = "Кто дежурит сейчас, по расписаниям и уровням эскалации.";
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
                          ("Кайтен: backend", 1, "Игорь", "16.11 10:00", "23.11 10:00");
                          ("Кайтен: backend", 2, "Миша", "16.11 10:00", "23.11 10:00");
                          ("Кайтен: mobile", 1, "Миша", "16.11 10:00", "23.11 10:00");
                          ("Кайтен: mobile", 2, "Игорь", "16.11 10:00", "23.11 10:00");
                          ("Кайтен: QA релиза", 1, "Олег", "18.11 09:00", "21.11 09:00");
                          ("Кайтен: эскалация", 3, "Аня", "01.11 00:00", "01.12 00:00");
                        ]) );
               ]));
    };
    {
      name = "acknowledge_incident";
      about = "Взять инцидент в работу.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Id инцидента, например Q1KAI8C3" ];
      run = (fun arguments -> move "acknowledged" arguments);
    };
    {
      name = "resolve_incident";
      about = "Закрыть инцидент.";
      access = Tool.Changes;
      fields = [ Tool.required "incident_id" `String "Id инцидента" ];
      run = (fun arguments -> move "resolved" arguments);
    };
  ]

let grafana () =
  [
    {
      Tool.name = "search_dashboards";
      about = "Дашборды Grafana; фильтр по подстроке в названии.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Часть названия" ];
      run =
        (fun arguments ->
          let dashboards =
            [
              ("kaiten-checkout", "Checkout: ошибки и задержки", "Кайтен", [ "checkout"; "sre" ]);
              ("kaiten-payments", "Платежи: СБП и карты", "Кайтен", [ "payments"; "sbp" ]);
              ("kaiten-api", "API: RED-метрики", "Кайтен", [ "api"; "sre" ]);
              ("kaiten-push", "Пуши: доставка APNs и FCM", "Кайтен", [ "push"; "mobile" ]);
              ("kaiten-release", "Релиз 2.4: канарейка", "Релизы", [ "release"; "2.4" ]);
              ("kaiten-k8s", "Кластер prod: узлы и поды", "Инфраструктура", [ "kubernetes" ]);
              ("kaiten-business", "Заказы и выручка", "Бизнес", [ "orders" ]);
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
      about = "PromQL-запрос за последние два часа с шагом 10 минут. Понимает заказы, 5xx checkout и CPU.";
      access = Tool.Reads;
      fields = [ Tool.optional "expr" `String "Например: sum(rate(orders_created_total[5m]))" ];
      run =
        (fun arguments ->
          let orders = ([ "order" ], "sum(rate(orders_created_total[5m])) * 60", "заказов/мин", [ 42.; 48.; 55.; 61.; 66.; 52.; 38.; 35.; 37.; 40.; 43.; 45. ]) in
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
      about = "Правила алертов Grafana и их состояние.";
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
                          ("ar-orders-drop", "Заказов меньше 40 в минуту", "firing", "api", "10m");
                          ("ar-sbp-latency", "СБП p95 > 3 с", "firing", "payments", "5m");
                          ("ar-checkout-cpu", "CPU checkout > 2 ядер", "pending", "checkout", "15m");
                          ("ar-push-backlog", "Очередь пушей > 5000", "pending", "push", "10m");
                          ("ar-web-lcp", "LCP web > 2.5 с", "normal", "web", "30m");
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
      about = "Поды кластера prod.";
      access = Tool.Reads;
      fields = [ Tool.optional "namespace" `String "Неймспейс, по умолчанию все" ];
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
      about = "Деплойменты кластера prod с репликами.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("deployments", `List (List.map deployment deployments)) ]));
    };
    {
      name = "pods_log";
      about = "Последние строки лога пода.";
      access = Tool.Reads;
      fields = [ Tool.required "name" `String "Имя пода, например checkout-5c4b7f9d8-m4q9z" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "name") (fun pod ->
              Option.to_result ~none:("Нет пода " ^ pod)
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
      about = "Изменить число реплик деплоймента (0–8).";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "Имя деплоймента, например checkout"; Tool.required "replicas" `Integer "Сколько реплик" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "name") (fun name ->
              Result.bind (integer arguments "replicas") (fun count ->
                  Result.bind
                    (Option.to_result ~none:("Нет деплоймента " ^ name) (List.find_opt (fun (n, _, _, _) -> n = name) deployments))
                    (fun found ->
                      if count < 0 || count > List.length suffixes then Error "В демо-кластере от 0 до 8 реплик"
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
        (1, "Мария Королёва", "Москва", "ios", "ул. Тверская, 12", "2025-03-14");
        (2, "Дмитрий Орлов", "Москва", "android", "", "2026-11-17");
        (3, "Алина Сафина", "Казань", "ios", "ул. Баумана, 5", "2024-09-02");
        (4, "Павел Громов", "Санкт-Петербург", "web", "Невский пр., 88", "2025-06-21");
        (5, "Екатерина Лис", "Москва", "android", "Ленинский пр., 41", "2025-12-30");
        (6, "Тимур Ахметов", "Казань", "ios", "ул. Пушкина, 3", "2026-02-11");
        (7, "Ольга Белова", "Санкт-Петербург", "android", "ул. Рубинштейна, 20", "2026-08-05");
        (8, "Никита Зуев", "Москва", "web", "Цветной бул., 7", "2026-10-19");
      ]
  in
  let tables = [ ("orders", orders); ("users", users) ] in
  [
    {
      Tool.name = "list_tables";
      about = "Таблицы базы kaiten (только чтение).";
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
        "Только чтение. Понимает: SELECT * FROM orders|users [LIMIT n]; SELECT * FROM orders WHERE status = '…'; SELECT status, count(*) FROM orders GROUP BY status; SELECT count(*) FROM orders|users.";
      access = Tool.Reads;
      fields = [ Tool.required "sql" `String "SQL-запрос" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "sql") (fun sql ->
              let words =
                String.lowercase_ascii sql
                |> String.map (fun c -> match c with '\n' | '\t' | '\r' | ';' -> ' ' | other -> other)
                |> String.split_on_char ' '
                |> List.filter (fun word -> word <> "")
              in
              let table name = Option.to_result ~none:("Нет таблицы " ^ name) (List.assoc_opt name tables) in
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
                      Option.to_result ~none:"LIMIT должен быть числом"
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
              | "select" :: _ -> Error "Демо-база понимает только запросы из описания инструмента"
              | _ -> Error "Только чтение: разрешены лишь SELECT-запросы"));
    };
  ]

let stripe () =
  let intents =
    [
      ("pi_3QKa1041", 189000, "Мария Королёва", "Заказ #1041", "succeeded", "");
      ("pi_3QKa1042", 245000, "Екатерина Лис", "Заказ #1042", "succeeded", "");
      ("pi_3QKa1043", 99000, "Мария Королёва", "Заказ #1043", "processing", "");
      ("pi_3QKa1044", 312000, "Ольга Белова", "Заказ #1044", "requires_payment_method", "sbp_gateway_timeout: шлюз СБП не ответил за 30 с (504)");
      ("pi_3QKa1046", 278000, "Павел Громов", "Заказ #1046", "succeeded", "");
      ("pi_3QKa1047", 134000, "Тимур Ахметов", "Заказ #1047", "requires_payment_method", "sbp_gateway_timeout: шлюз СБП не ответил за 30 с (504)");
      ("pi_3QKa1049", 405000, "Никита Зуев", "Заказ #1049", "succeeded", "");
      ("pi_3QKb1049", 405000, "Никита Зуев", "Заказ #1049 (повторное списание, KAI-113)", "succeeded", "");
      ("pi_3QKa1050", 117000, "Дмитрий Орлов", "Заказ #1050", "canceled", "");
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
      about = "Баланс аккаунта Кайтена в копейках.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          let back = Hashtbl.fold (fun _ amount sum -> sum + amount) refunded 0 in
          Ok (`Assoc [ ("available", `Int (4_812_300_00 - back)); ("pending", `Int 1_244_000_00); ("currency", `String "rub") ]));
    };
    {
      name = "list_payment_intents";
      about = "Платежи за сегодня, суммы в копейках.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "succeeded, processing, requires_payment_method, canceled" ];
      run =
        (fun arguments ->
          let keeps (_, _, _, _, status, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = status) (Tool.text arguments "status") in
          Ok (`Assoc [ ("payment_intents", `List (List.map intent (List.filter keeps intents))) ]));
    };
    {
      name = "create_refund";
      about = "Вернуть деньги по платежу целиком или частично.";
      access = Tool.Changes;
      fields =
        [ Tool.required "payment_intent" `String "Id платежа, например pi_3QKb1049"; Tool.optional "amount" `Integer "Сумма в копейках, по умолчанию остаток" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "payment_intent") (fun id ->
              Result.bind
                (Option.to_result ~none:("Нет платежа " ^ id) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) intents))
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
                  | "succeeded" when left = 0 -> Error ("Платёж " ^ id ^ " уже возвращён полностью")
                  | "succeeded" -> Error (Printf.sprintf "Можно вернуть от 1 до %d копеек" left)
                  | other -> Error ("Платёж в статусе " ^ other ^ ", возвращать нечего"))));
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
      about = "Сработавшие алармы CloudWatch в eu-central-1.";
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
                          ("kaiten-prod-checkout-5xx", "ALARM", "AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "> 50 за 5 мин", "08:56");
                          ("kaiten-prod-sbp-latency", "ALARM", "Kaiten/Payments", "SbpLatencyP95", "> 3000 мс", "09:04");
                          ("kaiten-prod-rds-cpu", "ALARM", "AWS/RDS", "CPUUtilization", "> 80%", "09:15");
                          ("kaiten-prod-sqs-push-backlog", "ALARM", "AWS/SQS", "ApproximateNumberOfMessagesVisible", "> 5000", "07:40");
                          ("kaiten-prod-lambda-receipts-errors", "INSUFFICIENT_DATA", "AWS/Lambda", "Errors", "> 5", "09:30");
                        ]) );
               ]));
    };
    {
      name = "get_metric_data";
      about = "Метрика CloudWatch за два часа с шагом 10 минут: RDS CPU, 5xx балансировщика или очередь пушей.";
      access = Tool.Reads;
      fields = [ Tool.optional "metric" `String "CPUUtilization, HTTPCode_Target_5XX_Count или ApproximateNumberOfMessagesVisible" ];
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
      about = "EC2-инстансы аккаунта kaiten-prod.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("instances", `List (List.map instance instances)) ]));
    };
    {
      name = "start_instances";
      about = "Запустить остановленный инстанс.";
      access = Tool.Changes;
      fields = [ Tool.required "instance_id" `String "Id инстанса, например i-0f6a8b4d7a2e90006" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "instance_id") (fun id ->
              Option.to_result ~none:("Нет инстанса " ^ id)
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
        ("last_purge", `String (Option.value ~default:"вчера 18:12" (Hashtbl.find_opt purged name)));
      ]
  in
  [
    {
      Tool.name = "zones_list";
      about = "Зоны аккаунта Кайтен с трафиком за сутки.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("zones", `List (List.map zone zones)) ]));
    };
    {
      name = "get_zone_analytics";
      about = "Запросы и 5xx зоны за два часа с шагом 10 минут.";
      access = Tool.Reads;
      fields = [ Tool.optional "zone" `String "Домен, по умолчанию kaiten.ru" ];
      run =
        (fun arguments ->
          let name = Option.value ~default:"kaiten.ru" (Tool.text arguments "zone") in
          Option.to_result ~none:("Нет зоны " ^ name)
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
      about = "Cloudflare Workers аккаунта.";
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
                          ("geo-redirect", "kaiten.ru/*", 1_210_000, 14, "3 дня назад");
                          ("menu-cache", "api.kaiten.ru/v1/restaurants*", 402_000, 2, "вчера 18:10");
                          ("sbp-webhook-relay", "kaitenpay.ru/sbp/*", 38_000, 1_870, "09:12");
                          ("promo-ab", "kaiten-promo.ru/*", 48_000, 0, "вчера 12:30");
                          ("onboarding-flags", "kaiten.app/onboarding*", 96_000, 31, "вчера 17:40");
                        ]) );
               ]));
    };
    {
      name = "purge_cache";
      about = "Сбросить кэш зоны целиком или по одному пути.";
      access = Tool.Changes;
      fields = [ Tool.required "zone" `String "Домен, например kaiten.ru"; Tool.optional "path" `String "Путь, например /menu; без него — весь кэш" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "zone") (fun name ->
              Option.to_result ~none:("Нет зоны " ^ name)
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
      (7101, "CI", "feat/onboarding-screens", Some 215, "pull_request", "Лена", 512, "09:24");
      (7099, "CI", "fix/ios-push", Some 216, "pull_request", "Миша", 0, "09:42");
      (7102, "iOS build", "fix/ios-push", Some 216, "pull_request", "Миша", 0, "09:43");
      (7100, "CI", "fix/sbp-payments", Some 212, "pull_request", "Игорь", 468, "09:03");
      (7098, "Deploy prod", "main", None, "push", "Игорь", 655, "08:44");
      (7096, "CI", "main", None, "push", "Игорь", 431, "08:38");
      (7097, "E2E nightly", "main", None, "schedule", "github-actions", 1430, "03:00");
      (7095, "CI", "feat/reorder", Some 214, "pull_request", "Миша", 96, "вчера 16:20");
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
           (71011, `Success); (71012, `Success); (71013, `Failed_at "Playwright: онбординг"); (71014, `Success);
           (70991, `Success); (70992, `In_progress); (70993, `Queued);
           (71021, `Queued);
           (71001, `Success); (71002, `Success); (71003, `Success);
           (70981, `Success); (70982, `Success);
           (70971, `Failed_at "Playwright: оплата СБП");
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
    Result.bind (integer arguments "run_id") (fun id ->
        Option.to_result ~none:("Нет запуска " ^ string_of_int id) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) runs))
  in
  [
    {
      Tool.name = "list_workflow_runs";
      about = "Запуски GitHub Actions в kaiten/app, новые сначала.";
      access = Tool.Reads;
      fields = [ Tool.optional "branch" `String "Ветка, например main" ];
      run =
        (fun arguments ->
          let keeps (_, _, branch, _, _, _, _, _) = Option.fold ~none:true ~some:(fun wanted -> wanted = branch) (Tool.text arguments "branch") in
          Ok (`Assoc [ ("workflow_runs", `List (List.map run (List.filter keeps runs))) ]));
    };
    {
      name = "list_workflow_jobs";
      about = "Джобы одного запуска.";
      access = Tool.Reads;
      fields = [ Tool.required "run_id" `Integer "Id запуска, например 7101" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _, _, _, _, _, _) -> `Assoc [ ("jobs", `List (List.map job (List.filter (fun (_, owner, _, _) -> owner = id) jobs))) ])
            (found arguments));
    };
    {
      name = "get_job_logs";
      about = "Лог джоба.";
      access = Tool.Reads;
      fields = [ Tool.required "job_id" `Integer "Id джоба, например 71013" ];
      run =
        (fun arguments ->
          Result.bind (integer arguments "job_id") (fun id ->
              Option.to_result ~none:("Нет джоба " ^ string_of_int id)
                (Option.map
                   (fun (_, _, name, _) ->
                     let lines =
                       match Option.value ~default:`Queued (Hashtbl.find_opt job_states id) with
                       | `Failed_at "Playwright: онбординг" ->
                           [
                             "Running 24 tests using 4 workers";
                             "✓ catalog › filter by cuisine (2.1s)";
                             "✘ onboarding › address step is shown before catalog (30.0s)";
                             "Error: locator('[data-test=address-input]') not visible: timeout 30000ms";
                             "Флаг new-onboarding выключен в тестовом окружении — показан старый онбординг";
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
      about = "Перезапустить упавшие джобы запуска.";
      access = Tool.Changes;
      fields = [ Tool.required "run_id" `Integer "Id запуска" ];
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
              | _ -> Error ("В запуске " ^ string_of_int id ^ " нет упавших джобов")));
    };
  ]

let launchdarkly () =
  let flags =
    [
      ("new-onboarding", "Новый онбординг: экраны 1–3", "Лена", "KAI-105", "Новые экраны онбординга с шагом адреса до каталога.");
      ("checkout-v2", "Новый checkout 2.4", "Игорь", "KAI-111", "Kill switch нового checkout: выключение возвращает старую форму адреса.");
      ("sbp-payments", "Оплата через СБП", "Игорь", "KAI-104", "Показывать СБП среди способов оплаты.");
      ("ios-push-v2", "Пуши через новый APNs-ключ", "Миша", "KAI-108", "Отправка пушей iOS через новый ключ и токены.");
      ("address-autodetect", "Автоопределение адреса", "Лена", "KAI-112", "Подставлять адрес по геолокации на шаге адреса.");
      ("reorder-one-tap", "Повтор заказа в один тап", "Миша", "KAI-109", "Кнопка «Повторить» в истории заказов.");
    ]
  in
  let states =
    Hashtbl.of_seq
      (List.to_seq
         [
           ("new-onboarding", (`On, 20, "вчера 17:40"));
           ("checkout-v2", (`On, 100, "08:46"));
           ("sbp-payments", (`On, 50, "08:30"));
           ("ios-push-v2", (`On, 10, "вчера 15:05"));
           ("address-autodetect", (`Off, 0, "3 дня назад"));
           ("reorder-one-tap", (`Off, 0, "неделю назад"));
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
    Result.bind (Tool.needed arguments "flagKey") (fun key ->
        Option.to_result ~none:("Нет флага " ^ key) (List.find_opt (fun (k, _, _, _, _) -> k = key) flags))
  in
  [
    {
      Tool.name = "list-feature-flags";
      about = "Флаги проекта kaiten в окружении production.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("flags", `List (List.map (fun found -> `Assoc (flag found)) flags)) ]));
    };
    {
      name = "get-feature-flag";
      about = "Один флаг с описанием.";
      access = Tool.Reads;
      fields = [ Tool.required "flagKey" `String "Ключ флага, например new-onboarding" ];
      run =
        (fun arguments ->
          Result.map (fun ((_, _, _, _, description) as found) -> `Assoc (flag found @ [ ("description", `String description) ])) (found arguments));
    };
    {
      name = "patch-feature-flag";
      about = "Включить или выключить флаг и задать процент раскатки. Без state переключает флаг.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "flagKey" `String "Ключ флага";
          Tool.optional "state" `String "on или off";
          Tool.optional "rollout" `Integer "Процент пользователей, 0–100";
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
                   ~some:(function "on" -> Ok `On | "off" -> Ok `Off | other -> Error ("state должен быть on или off, а не " ^ other))
                   (Tool.text arguments "state"))
                (fun next ->
                  let percent = Tool.number arguments "rollout" ~default:(match (current, next) with `Off, `On when rollout = 0 -> 100 | _ -> rollout) in
                  if percent < 0 || percent > 100 then Error "rollout должен быть от 0 до 100"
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
        "Воронка онбординга",
        "Все пользователи за 7 дней: 8 из 12 в интервью бросали на шаге адреса — здесь видно то же.",
        "вчера",
        `Funnel
          [
            ("Открыли приложение", 12400);
            ("Экран приветствия", 11200);
            ("Шаг адреса", 9800);
            ("Каталог", 3900);
            ("Корзина", 2100);
            ("Оплата", 1500);
            ("Заказ оформлен", 1320);
          ] );
      ( 302,
        "new-onboarding: путь до первого заказа",
        "Только пользователи с флагом new-onboarding (20% раскатки).",
        "сегодня 09:00",
        `Funnel [ ("Показан новый онбординг", 2480); ("Шаг адреса", 2290); ("Каталог", 1240); ("Первый заказ", 610) ] );
      ( 303,
        "Заказы по часам (вчера)",
        "Пики в обед и вечером.",
        "сегодня 00:05",
        `Trend
          (series ~start:(0, 0) ~step:60
             [ 12.; 6.; 3.; 2.; 2.; 4.; 18.; 46.; 88.; 120.; 140.; 210.; 380.; 420.; 300.; 190.; 170.; 260.; 520.; 640.; 590.; 410.; 220.; 90. ]) );
      ( 304,
        "Ошибки checkout в клиенте",
        "Событие checkout_error; рост с 08:50 после выката 2.4-rc3.",
        "09:45",
        `Trend (series ~start:(8, 0) ~step:10 [ 3.; 4.; 2.; 5.; 4.; 96.; 140.; 131.; 122.; 118.; 109.; 101. ]) );
      ( 305,
        "Активные пользователи сейчас",
        "Уникальные пользователи за 10 минут.",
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
      about = "Сохранённые инсайты проекта Кайтен.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("insights", `List (List.map (fun insight -> `Assoc (summary insight)) insights)) ]));
    };
    {
      name = "insight-get";
      about = "Данные инсайта: точки тренда или шаги воронки.";
      access = Tool.Reads;
      fields = [ Tool.required "insightId" `Integer "Id инсайта, например 301" ];
      run =
        (fun arguments ->
          Result.bind (integer arguments "insightId") (fun id ->
              Option.to_result ~none:("Нет инсайта " ^ string_of_int id)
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
    Result.bind (Tool.needed arguments "container_id") (fun wanted ->
        Option.to_result ~none:("Нет контейнера " ^ wanted) (List.find_opt (fun (id, name, _, _) -> id = wanted || name = wanted) containers))
  in
  [
    {
      Tool.name = "list_containers";
      about = "Контейнеры локального docker compose Кайтена.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("containers", `List (List.map container containers)) ]));
    };
    {
      name = "list_images";
      about = "Локальные образы.";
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
      about = "Последние строки лога контейнера.";
      access = Tool.Reads;
      fields = [ Tool.required "container_id" `String "Id или имя, например kaiten-checkout" ];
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
                | "sbp-mock" -> [ "sbp-mock 1.2: mode=slow, delay=30000ms (воспроизводим KAI-104)"; "POST /qr -> 504 after 30000ms" ]
                | "kaiten-push" -> [ "APNs sandbox: BadDeviceToken (KAI-108)"; "FCM: sent 12" ]
                | "postgres" -> [ "database system is ready to accept connections" ]
                | _ -> [ "listening"; "GET /healthz 200" ]
              in
              `Assoc [ ("container", `String name); ("lines", `List (List.map (fun line -> `String line) lines)) ])
            (found arguments));
    };
    {
      name = "restart_container";
      about = "Перезапустить контейнер.";
      access = Tool.Changes;
      fields = [ Tool.required "container_id" `String "Id или имя контейнера" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((id, _, _, _) as found) ->
              Hashtbl.replace states id (`Up "Less than a second");
              container found)
            (found arguments));
    };
  ]

let servers : (string * (unit -> Tool.t list)) list =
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
