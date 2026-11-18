let slack () =
  let channels =
    [
      ("C01", "kaiten-dev", "Разработка Кайтена. Релиз 2.4 в пятницу");
      ("C02", "design", "Макеты, ревью, онбординг");
      ("C03", "incidents", "Прод горит — пишем сюда");
    ]
  in
  let history =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( "C01",
             [
               ("09:12", "Аня", "Доброе! Напоминаю: в пятницу релиз 2.4, фриз в четверг в 18:00", 2, [ "👍 4" ]);
               ("09:40", "Игорь", "KAI-104 (оплата через СБП) почти готов, жду ревью PR #212", 1, []);
               ("10:05", "Олег", "На стейдже падает корзина при пустом адресе, завёл KAI-111", 3, [ "👀 2" ]);
               ("10:31", "Миша", "Пуши на iOS чиню, KAI-108 возьму после обеда", 0, []);
               ("11:02", "Игорь", "Sentry сыпет TypeError в checkout.ts — это тот же баг, что KAI-111?", 2, []);
               ("11:15", "Аня", "Давайте на стендапе решим, что выкидываем из 2.4 — KAI-109 под вопросом", 5, [ "🙏 3" ]);
             ] );
           ( "C02",
             [
               ("10:00", "Лена", "Новые экраны онбординга в Miro, доска «Онбординг: путь пользователя»", 1, [ "🔥 3" ]);
               ("10:20", "Аня", "Шаг с адресом точно нужен до каталога?", 2, []);
               ("10:44", "Лена", "Да, без адреса не показать рестораны. Но можно автоопределение", 0, []);
             ] );
           ( "C03",
             [
               ("08:55", "Sentry", "🔴 TypeError: Cannot read properties of undefined (reading 'street') — checkout.ts:88, 312 событий", 4, []);
               ("09:03", "Игорь", "Смотрю. Похоже на пустой адрес после миграции профиля", 0, [ "👀 1" ]);
             ] );
         ])
  in
  let message (time, user, text, replies, reactions) =
    `Assoc
      [
        ("ts", `String time);
        ("user", `String user);
        ("text", `String text);
        ("replies", `Int replies);
        ("reactions", `List (List.map (fun reaction -> `String reaction) reactions));
      ]
  in
  let channel arguments = Option.to_result ~none:"Нужен channel_id" (Tool.text arguments "channel_id") in
  [
    {
      Tool.name = "slack_list_channels";
      about = "Каналы рабочего пространства.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "channels",
                   `List
                     (List.map
                        (fun (id, name, topic) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("topic", `String topic);
                              ("messages", `Int (List.length (Option.value ~default:[] (Hashtbl.find_opt history id))));
                            ])
                        channels) );
               ]));
    };
    {
      name = "slack_get_channel_history";
      about = "Последние сообщения канала, старые сначала.";
      access = Tool.Reads;
      fields = [ Tool.required "channel_id" `String "Id канала, например C01"; Tool.optional "limit" `Integer "Сколько сообщений" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Option.value ~default:[] (Hashtbl.find_opt history id) in
              let limit = Tool.number arguments "limit" ~default:50 in
              let skip = max 0 (List.length all - limit) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (channel arguments));
    };
    {
      name = "slack_post_message";
      about = "Отправить сообщение в канал.";
      access = Tool.Changes;
      fields = [ Tool.required "channel_id" `String "Id канала"; Tool.required "text" `String "Текст" ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun id ->
              Result.map
                (fun text ->
                  let now = Unix.localtime (Unix.time ()) in
                  let posted = (Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min, "Вы", text, 0, []) in
                  Hashtbl.replace history id (Option.value ~default:[] (Hashtbl.find_opt history id) @ [ posted ]);
                  message posted)
                (Tool.needed arguments "text")));
    };
  ]

let jira () =
  let issues =
    ref
      [
        ("KAI-101", "Story", "Каталог ресторанов: фильтр по кухне", "Готово", "Игорь", "Средний", 5);
        ("KAI-104", "Story", "Оплата через СБП", "Ревью", "Игорь", "Высокий", 8);
        ("KAI-105", "Story", "Онбординг: новые экраны", "В работе", "Лена", "Высокий", 5);
        ("KAI-107", "Task", "Аналитика воронки онбординга", "К работе", "Аня", "Средний", 3);
        ("KAI-108", "Bug", "Пуши не приходят на iOS 18", "В работе", "Миша", "Высокий", 3);
        ("KAI-109", "Story", "Повтор заказа в один тап", "К работе", "Миша", "Низкий", 5);
        ("KAI-111", "Bug", "Корзина падает при пустом адресе", "К работе", "Игорь", "Критичный", 2);
        ("KAI-112", "Task", "Автоопределение адреса", "К работе", "Лена", "Средний", 3);
        ("KAI-113", "Bug", "Двойное списание при повторе оплаты", "Тест", "Олег", "Критичный", 3);
      ]
  in
  let issue (key, kind, summary, status, assignee, priority, points) =
    `Assoc
      [
        ("key", `String key);
        ("type", `String kind);
        ("summary", `String summary);
        ("status", `String status);
        ("assignee", `String assignee);
        ("priority", `String priority);
        ("points", `Int points);
      ]
  in
  let found key = List.find_opt (fun (k, _, _, _, _, _, _) -> k = key) !issues in
  [
    {
      Tool.name = "searchJiraIssuesUsingJql";
      about = "Задачи по JQL. Понимает status = \"…\", assignee = \"…\", type = \"…\" через AND; пустой запрос — весь спринт.";
      access = Tool.Reads;
      fields = [ Tool.optional "jql" `String "Например: status = \"В работе\" AND assignee = \"Игорь\"" ];
      run =
        (fun arguments ->
          let conditions =
            List.filter_map
              (fun part ->
                match String.split_on_char '=' part with
                | [ field; value ] ->
                    let unquoted = String.trim value |> String.split_on_char '"' |> String.concat "" in
                    Some (String.lowercase_ascii (String.trim field), unquoted)
                | _ -> None)
              (let text = Option.value ~default:"" (Tool.text arguments "jql") in
               let rec go start i acc =
                 if i + 5 > String.length text then List.rev (String.sub text start (String.length text - start) :: acc)
                 else if String.uppercase_ascii (String.sub text i 5) = " AND " then go (i + 5) (i + 5) (String.sub text start (i - start) :: acc)
                 else go start (i + 1) acc
               in
               go 0 0 [])
          in
          let keeps (_, kind, _, status, assignee, _, _) =
            List.for_all
              (fun (field, value) ->
                match field with
                | "status" -> status = value
                | "assignee" -> assignee = value
                | "type" -> kind = value
                | _ -> true)
              conditions
          in
          Ok (`Assoc [ ("issues", `List (List.map issue (List.filter keeps !issues))) ]));
    };
    {
      name = "getJiraIssue";
      about = "Одна задача с описанием.";
      access = Tool.Reads;
      fields = [ Tool.required "issueIdOrKey" `String "Ключ, например KAI-104" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "issueIdOrKey") (fun key ->
              Option.to_result ~none:("Нет задачи " ^ key)
                (Option.map
                   (fun found ->
                     match issue found with
                     | `Assoc fields -> `Assoc (fields @ [ ("description", `String "Описание задачи из демо-Jira.") ])
                     | other -> other)
                   (found key))));
    };
    {
      name = "transitionJiraIssue";
      about = "Перевести задачу в другой статус.";
      access = Tool.Changes;
      fields = [ Tool.required "issueIdOrKey" `String "Ключ"; Tool.required "status" `String "Новый статус" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "issueIdOrKey") (fun key ->
              Result.bind (Tool.needed arguments "status") (fun status ->
                  Option.to_result ~none:("Нет задачи " ^ key)
                    (Option.map
                       (fun (k, kind, summary, _, assignee, priority, points) ->
                         let moved = (k, kind, summary, status, assignee, priority, points) in
                         issues := List.map (fun ((k', _, _, _, _, _, _) as i) -> if k' = key then moved else i) !issues;
                         issue moved)
                       (found key)))));
    };
  ]

let miro () =
  let boards = [ ("B1", "Ретро спринта 13"); ("B2", "Онбординг: путь пользователя") ] in
  let items =
    ref
      [
        ("B1", "f1", "frame", "Что было хорошо", "gray", 0, 0, 300, 420, "");
        ("B1", "f2", "frame", "Что мешало", "gray", 340, 0, 300, 420, "");
        ("B1", "f3", "frame", "Действия", "gray", 680, 0, 300, 420, "");
        ("B1", "s1", "sticky", "Быстро закрыли каталог", "green", 20, 60, 120, 90, "f1");
        ("B1", "s2", "sticky", "Ревью стало быстрее", "green", 160, 60, 120, 90, "f1");
        ("B1", "s3", "sticky", "Стейдж падал 3 раза", "red", 360, 60, 120, 90, "f2");
        ("B1", "s4", "sticky", "Требования по СБП менялись", "red", 500, 60, 120, 90, "f2");
        ("B1", "s5", "sticky", "Мониторинг стейджа — Игорь", "yellow", 700, 60, 120, 90, "f3");
        ("B1", "s6", "sticky", "Фриз за сутки до релиза", "yellow", 840, 60, 120, 90, "f3");
        ("B2", "o1", "sticky", "Приветствие", "blue", 0, 0, 140, 90, "");
        ("B2", "o2", "sticky", "Адрес", "blue", 180, 0, 140, 90, "");
        ("B2", "o3", "sticky", "Каталог", "blue", 360, 0, 140, 90, "");
        ("B2", "o4", "sticky", "Первый заказ", "blue", 540, 0, 140, 90, "");
        ("B2", "o5", "sticky", "Автоопределение адреса? (KAI-112)", "yellow", 180, 130, 140, 90, "");
      ]
  in
  let item (_, id, kind, text, color, x, y, width, height, parent) =
    `Assoc
      [
        ("id", `String id);
        ("type", `String kind);
        ("text", `String text);
        ("color", `String color);
        ("x", `Int x);
        ("y", `Int y);
        ("width", `Int width);
        ("height", `Int height);
        ("parent", `String parent);
      ]
  in
  [
    {
      Tool.name = "board_list";
      about = "Доски.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("boards", `List (List.map (fun (id, name) -> `Assoc [ ("id", `String id); ("name", `String name) ]) boards)) ]));
    };
    {
      name = "board_list_items";
      about = "Стикеры, рамки и тексты доски с координатами.";
      access = Tool.Reads;
      fields = [ Tool.required "board_id" `String "Id доски, например B1" ];
      run =
        (fun arguments ->
          Result.map
            (fun board ->
              `Assoc
                [
                  ("name", `String (Option.value ~default:"" (List.assoc_opt board boards)));
                  ("items", `List (List.filter_map (fun ((b, _, _, _, _, _, _, _, _, _) as i) -> if b = board then Some (item i) else None) !items));
                ])
            (Tool.needed arguments "board_id"));
    };
    {
      name = "board_create_sticky";
      about = "Добавить стикер на доску.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "board_id" `String "Id доски";
          Tool.required "text" `String "Текст";
          Tool.optional "color" `String "yellow, green, red, blue";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "board_id") (fun board ->
              Result.map
                (fun text ->
                  let count = List.length !items in
                  let sticky =
                    ( board,
                      "n" ^ string_of_int count,
                      "sticky",
                      text,
                      Option.value ~default:"yellow" (Tool.text arguments "color"),
                      40 * (count mod 10),
                      460,
                      120,
                      90,
                      "" )
                  in
                  items := !items @ [ sticky ];
                  item sticky)
                (Tool.needed arguments "text")));
    };
  ]

let github () =
  let pulls =
    [
      (212, "СБП: оплата и возвраты", "Игорь", "open", "passing", "1 одобрение, ждёт второе", "KAI-104");
      (215, "Онбординг: экраны 1–3", "Лена", "open", "failing", "нет ревью", "KAI-105");
      (216, "Фикс пушей на iOS 18", "Миша", "draft", "pending", "черновик", "KAI-108");
      (209, "Фильтр по кухне", "Игорь", "merged", "passing", "влит", "KAI-101");
    ]
  in
  [
    {
      Tool.name = "list_pull_requests";
      about = "Pull request'ы репозитория kaiten/app.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "open, merged или all" ];
      run =
        (fun arguments ->
          let state = Option.value ~default:"all" (Tool.text arguments "state") in
          Ok
            (`Assoc
               [
                 ( "pulls",
                   `List
                     (List.filter_map
                        (fun (number, title, author, st, checks, review, issue) ->
                          if state = "all" || state = st || (state = "open" && st = "draft") then
                            Some
                              (`Assoc
                                 [
                                   ("number", `Int number);
                                   ("title", `String title);
                                   ("author", `String author);
                                   ("state", `String st);
                                   ("checks", `String checks);
                                   ("review", `String review);
                                   ("issue", `String issue);
                                 ])
                          else None)
                        pulls) );
               ]));
    };
  ]

let calendar () =
  let events =
    [
      ("10:00", "10:15", "Стендап Кайтена", "Аня, Игорь, Лена, Миша, Олег", "Zoom");
      ("12:00", "13:00", "Ревью онбординга", "Лена, Аня", "Переговорка «Васаби»");
      ("15:00", "15:30", "Груминг 2.5", "Аня, Игорь, Миша", "Zoom");
      ("17:30", "18:00", "Go/no-go релиза 2.4", "Все", "Zoom");
    ]
  in
  [
    {
      Tool.name = "list_events";
      about = "События календаря на сегодня.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "events",
                   `List
                     (List.map
                        (fun (start, finish, title, people, place) ->
                          `Assoc [ ("start", `String start); ("end", `String finish); ("title", `String title); ("attendees", `String people); ("place", `String place) ])
                        events) );
               ]));
    };
  ]

let sentry () =
  let issues =
    [
      ("S-881", "TypeError: Cannot read properties of undefined (reading 'street')", "checkout.ts:88", 312, 140, "error", "5 мин назад");
      ("S-874", "PaymentTimeout: SBP gateway 504", "payments/sbp.ts:41", 48, 31, "error", "1 ч назад");
      ("S-860", "Push token is not registered", "ios/PushService.swift:120", 1290, 610, "warning", "3 мин назад");
    ]
  in
  [
    {
      Tool.name = "search_issues";
      about = "Нерешённые ошибки проекта kaiten за сутки.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "issues",
                   `List
                     (List.map
                        (fun (id, title, culprit, count, users, level, seen) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("title", `String title);
                              ("culprit", `String culprit);
                              ("count", `Int count);
                              ("users", `Int users);
                              ("level", `String level);
                              ("lastSeen", `String seen);
                            ])
                        issues) );
               ]));
    };
  ]

let notion () =
  let pages =
    [
      ("N1", "Релиз 2.4: чеклист", "Аня", "вчера", "Фриз в четверг 18:00. Go/no-go в пятницу 17:30. Ответственный за релиз — Игорь.");
      ("N2", "Онбординг: исследование", "Лена", "3 дня назад", "8 из 12 пользователей бросают на шаге адреса. Гипотеза: автоопределение.");
      ("N3", "Дежурства по проду", "Игорь", "неделю назад", "Неделя 47 — Игорь, неделя 48 — Миша.");
    ]
  in
  let page (id, title, author, updated, _) = `Assoc [ ("id", `String id); ("title", `String title); ("author", `String author); ("updated", `String updated) ] in
  [
    {
      Tool.name = "search";
      about = "Страницы, в заголовке которых есть запрос.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Часть заголовка" ];
      run =
        (fun arguments ->
          let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments "query")) in
          let has (_, title, _, _, _) =
            let title = String.lowercase_ascii title and n = String.length query in
            let rec at i = i + n <= String.length title && (String.sub title i n = query || at (i + 1)) in
            n = 0 || at 0
          in
          Ok (`Assoc [ ("pages", `List (List.map page (List.filter has pages))) ]));
    };
    {
      name = "fetch";
      about = "Текст страницы.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Id страницы" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "id") (fun id ->
              Option.to_result ~none:("Нет страницы " ^ id)
                (Option.map
                   (fun ((_, _, _, _, text) as p) -> match page p with `Assoc fields -> `Assoc (fields @ [ ("text", `String text) ]) | other -> other)
                   (List.find_opt (fun (i, _, _, _, _) -> i = id) pages))));
    };
  ]
