let strings values = `List (List.map (fun value -> `String value) values)

let clock () =
  let now = Unix.localtime (Unix.time ()) in
  Printf.sprintf "%02d:%02d" now.tm_hour now.tm_min

let matches arguments key value = Option.fold ~none:true ~some:(String.equal value) (Tool.text arguments key)
let chosen arguments key current = Option.value ~default:current (Tool.text arguments key)

let searched arguments key texts =
  let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments key))
  and text = String.lowercase_ascii (String.concat " " texts) in
  let n = String.length query in
  let rec at i = i + n <= String.length text && (String.sub text i n = query || at (i + 1)) in
  n = 0 || at 0

let needed_number arguments key =
  Option.to_result ~none:("Нужен числовой аргумент " ^ key) (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key arguments))

let linear () =
  let issues =
    ref
      [
        ("MOB-31", "Пуши не приходят на iOS 18", "В работе", "Миша", "Срочно", "Релиз 2.4", "KAI-108", "После перехода на iOS 18 токены APNs не регистрируются. Sentry S-860, 1290 событий.");
        ("MOB-32", "Обновить APNs-сертификат", "Готово", "Миша", "Высокий", "Релиз 2.4", "KAI-108", "Старый сертификат истекает 1 декабря. Перевыпущен, ключ в хранилище.");
        ("MOB-34", "Экраны онбординга в приложении", "В работе", "Миша", "Высокий", "Релиз 2.4", "KAI-105", "Вёрстка по макетам Лены из Figma «Кайтен — Онбординг 2.4», экраны 1–4.");
        ("MOB-35", "Шаг «Адрес»: не пускать дальше с пустым полем", "К работе", "Миша", "Срочно", "Релиз 2.4", "KAI-111", "Клиентская защита от пустого адреса, пока Игорь чинит checkout.ts:88.");
        ("MOB-36", "Кнопка СБП на экране оплаты", "На ревью", "Миша", "Высокий", "Релиз 2.4", "KAI-104", "Переход в банк по deeplink и возврат на kaiten://pay/result.");
        ("MOB-37", "Геолокация для автоопределения адреса", "Бэклог", "Лена", "Средний", "Релиз 2.5", "KAI-112", "Запрос разрешения на геолокацию на шаге адреса. Нужен экран отказа.");
        ("MOB-38", "Повтор заказа из истории", "Бэклог", "Миша", "Низкий", "Релиз 2.5", "KAI-109", "Перенесено из 2.4 по решению стендапа.");
        ("MOB-39", "Смоук-тест сборки 2.4 в TestFlight", "К работе", "Олег", "Высокий", "Релиз 2.4", "KAI-113", "Пройти чек-лист из Airtable, особенно повтор оплаты.");
      ]
  in
  let fields (id, title, state, assignee, priority, project, jira, _) =
    [
      ("id", `String id);
      ("title", `String title);
      ("state", `String state);
      ("assignee", `String assignee);
      ("priority", `String priority);
      ("project", `String project);
      ("jira", `String jira);
    ]
  in
  let found id = Option.to_result ~none:("Нет задачи " ^ id) (List.find_opt (fun (i, _, _, _, _, _, _, _) -> i = id) !issues) in
  [
    {
      Tool.name = "list_issues";
      about = "Задачи команды Mobile в Linear; фильтры по статусу и исполнителю.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "Статус, например «В работе»"; Tool.optional "assignee" `String "Исполнитель, например Миша" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "issues",
                   `List
                     (List.filter_map
                        (fun ((_, _, state, assignee, _, _, _, _) as issue) ->
                          if matches arguments "state" state && matches arguments "assignee" assignee then Some (`Assoc (fields issue)) else None)
                        !issues) );
               ]));
    };
    {
      name = "get_issue";
      about = "Одна задача с описанием.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Идентификатор, например MOB-31" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, _, _, _, description) as issue) -> `Assoc (fields issue @ [ ("description", `String description) ]))
            (Result.bind (Tool.needed arguments "id") found));
    };
    {
      name = "update_issue";
      about = "Сменить статус, исполнителя или приоритет задачи.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "id" `String "Идентификатор";
          Tool.optional "state" `String "Новый статус";
          Tool.optional "assignee" `String "Новый исполнитель";
          Tool.optional "priority" `String "Срочно, Высокий, Средний, Низкий";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, title, state, assignee, priority, project, jira, description) ->
              let updated =
                (id, title, chosen arguments "state" state, chosen arguments "assignee" assignee, chosen arguments "priority" priority, project, jira, description)
              in
              issues := List.map (fun ((other, _, _, _, _, _, _, _) as issue) -> if other = id then updated else issue) !issues;
              `Assoc (fields updated @ [ ("description", `String description) ]))
            (Result.bind (Tool.needed arguments "id") found));
    };
  ]

let asana () =
  let projects = [ ("1201", "Запуск 2.4"); ("1202", "Партнёры: подключение СБП") ] in
  let tasks =
    ref
      [
        ("8801", "Тексты «Что нового в 2.4» для сторов", "В процессе", "Аня", "2026-11-19", "1201", "СБП, новый онбординг, исправление пушей на iOS (KAI-108).");
        ("8802", "Скриншоты нового онбординга для сторов", "К работе", "Лена", "2026-11-19", "1201", "Взять финальные экраны из Figma после ревью онбординга.");
        ("8803", "Пуш-рассылка «Платите через СБП»", "К работе", "Аня", "2026-11-21", "1201", "Только после фикса пушей на iOS (KAI-108), иначе половина не получит.");
        ("8804", "Промокод на первый заказ через СБП", "Готово", "Аня", "2026-11-17", "1201", "Код KAITEN-SBP, скидка 200 ₽, до конца года.");
        ("8805", "Обучить поддержку: двойное списание и возвраты", "В процессе", "Олег", "2026-11-20", "1201", "Скрипт в Confluence, связанный баг KAI-113.");
        ("8806", "Письмо ресторанам о запуске СБП", "В процессе", "Аня", "2026-11-20", "1202", "Список адресатов — пилотные рестораны из HubSpot.");
        ("8807", "Допсоглашение с банком «Восход» по СБП", "Готово", "Игорь", "2026-11-14", "1202", "Подписано, продовый мерчант-ID получен.");
        ("8808", "Подключить 5 пилотных ресторанов", "К работе", "Игорь", "2026-11-25", "1202", "Вёсла, Тесто, Хинкальная 108, Гриль-Бро, Булка.");
      ]
  in
  let fields (gid, name, section, assignee, due, project, _) =
    [
      ("gid", `String gid);
      ("name", `String name);
      ("section", `String section);
      ("assignee", `String assignee);
      ("due_on", `String due);
      ("completed", `Bool (section = "Готово"));
      ("project", `String (Option.value ~default:"" (List.assoc_opt project projects)));
    ]
  in
  let found gid = Option.to_result ~none:("Нет задачи " ^ gid) (List.find_opt (fun (g, _, _, _, _, _, _) -> g = gid) !tasks) in
  [
    {
      Tool.name = "asana_get_projects";
      about = "Проекты рабочего пространства Кайтен.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "projects",
                   `List
                     (List.map
                        (fun (gid, name) ->
                          `Assoc
                            [
                              ("gid", `String gid);
                              ("name", `String name);
                              ("tasks", `Int (List.length (List.filter (fun (_, _, _, _, _, project, _) -> project = gid) !tasks)));
                            ])
                        projects) );
               ]));
    };
    {
      name = "asana_search_tasks";
      about = "Задачи; фильтры по проекту, исполнителю и секции.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "project_gid" `String "Id проекта, например 1201";
          Tool.optional "assignee" `String "Исполнитель";
          Tool.optional "section" `String "К работе, В процессе, Готово";
        ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "tasks",
                   `List
                     (List.filter_map
                        (fun ((_, _, section, assignee, _, project, _) as task) ->
                          if matches arguments "project_gid" project && matches arguments "assignee" assignee && matches arguments "section" section then
                            Some (`Assoc (fields task))
                          else None)
                        !tasks) );
               ]));
    };
    {
      name = "asana_get_task";
      about = "Одна задача с заметками.";
      access = Tool.Reads;
      fields = [ Tool.required "task_gid" `String "Id задачи, например 8803" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, _, _, notes) as task) -> `Assoc (fields task @ [ ("notes", `String notes) ]))
            (Result.bind (Tool.needed arguments "task_gid") found));
    };
    {
      name = "asana_update_task";
      about = "Перенести задачу в секцию, сменить исполнителя или срок.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "task_gid" `String "Id задачи";
          Tool.optional "section" `String "К работе, В процессе, Готово";
          Tool.optional "assignee" `String "Новый исполнитель";
          Tool.optional "due_on" `String "Срок, ГГГГ-ММ-ДД";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (gid, name, section, assignee, due, project, notes) ->
              let updated = (gid, name, chosen arguments "section" section, chosen arguments "assignee" assignee, chosen arguments "due_on" due, project, notes) in
              tasks := List.map (fun ((other, _, _, _, _, _, _) as task) -> if other = gid then updated else task) !tasks;
              `Assoc (fields updated @ [ ("notes", `String notes) ]))
            (Result.bind (Tool.needed arguments "task_gid") found));
    };
  ]

let trello () =
  let lists = [ ("L1", "Сделать"); ("L2", "В процессе"); ("L3", "Готово") ] in
  let cards =
    ref
      [
        ("c1", "L1", "Фриз ветки release/2.4 (чт 18:00)", "Игорь", "2026-11-19", [ "Релиз" ]);
        ("c2", "L2", "Регресс 2.4 на стейдже", "Олег", "2026-11-19", [ "QA" ]);
        ("c3", "L1", "Починить KAI-111 до фриза", "Игорь", "2026-11-19", [ "Блокер" ]);
        ("c4", "L1", "Сборка iOS в TestFlight", "Миша", "2026-11-20", [ "iOS" ]);
        ("c5", "L2", "Сборка Android во внутреннее тестирование", "Миша", "2026-11-20", [ "Android" ]);
        ("c6", "L2", "Release notes 2.4 в Confluence", "Аня", "2026-11-20", [ "Доки" ]);
        ("c7", "L1", "Go/no-go релиза 2.4 (17:30)", "Аня", "2026-11-18", [ "Релиз" ]);
        ("c8", "L3", "Мониторинг стейджа (действие из ретро)", "Игорь", "2026-11-14", [ "Процесс" ]);
        ("c9", "L3", "Макеты онбординга утверждены", "Лена", "2026-11-16", [ "Дизайн" ]);
      ]
  in
  let card (id, list, name, member, due, labels) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("list_id", `String list);
        ("members", strings [ member ]);
        ("due", `String due);
        ("labels", strings labels);
      ]
  in
  let list arguments =
    Result.bind (Tool.needed arguments "listId") (fun id ->
        if List.mem_assoc id lists then Ok id else Error ("Нет списка " ^ id))
  in
  [
    {
      Tool.name = "get_lists";
      about = "Списки доски «Кайтен: чек-лист релиза 2.4».";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "lists",
                   `List
                     (List.map
                        (fun (id, name) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("cards", `Int (List.length (List.filter (fun (_, l, _, _, _, _) -> l = id) !cards)));
                            ])
                        lists) );
               ]));
    };
    {
      name = "get_cards_by_list_id";
      about = "Карточки одного списка.";
      access = Tool.Reads;
      fields = [ Tool.required "listId" `String "Id списка, например L1" ];
      run =
        (fun arguments ->
          Result.map
            (fun id -> `Assoc [ ("cards", `List (List.filter_map (fun ((_, l, _, _, _, _) as c) -> if l = id then Some (card c) else None) !cards)) ])
            (list arguments));
    };
    {
      name = "move_card";
      about = "Переложить карточку в другой список.";
      access = Tool.Changes;
      fields = [ Tool.required "cardId" `String "Id карточки, например c3"; Tool.required "listId" `String "Id списка" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.bind (Tool.needed arguments "cardId") (fun id ->
                  Option.to_result ~none:("Нет карточки " ^ id)
                    (Option.map
                       (fun (c, _, name, member, due, labels) ->
                         let moved = (c, target, name, member, due, labels) in
                         cards := List.map (fun ((other, _, _, _, _, _) as x) -> if other = id then moved else x) !cards;
                         card moved)
                       (List.find_opt (fun (c, _, _, _, _, _) -> c = id) !cards)))));
    };
    {
      name = "add_card_to_list";
      about = "Новая карточка в списке.";
      access = Tool.Changes;
      fields = [ Tool.required "listId" `String "Id списка"; Tool.required "name" `String "Название"; Tool.optional "member" `String "Участник" ];
      run =
        (fun arguments ->
          Result.bind (list arguments) (fun target ->
              Result.map
                (fun name ->
                  let added = ("c" ^ string_of_int (List.length !cards + 1), target, name, chosen arguments "member" "Вы", "", []) in
                  cards := !cards @ [ added ];
                  card added)
                (Tool.needed arguments "name")));
    };
  ]

let confluence () =
  let spaces = [ ("KAI", "Кайтен"); ("SUP", "Поддержка") ] in
  let pages =
    ref
      [
        ("101", "KAI", "Release notes 2.4", "Аня", "2026-11-17", "Оплата через СБП (KAI-104). Новый онбординг из четырёх экранов (KAI-105). Пуши на iOS 18 снова приходят (KAI-108). Исправлено падение корзины при пустом адресе (KAI-111).");
        ("102", "KAI", "СБП: схема интеграции и возвраты", "Игорь", "2026-11-12", "Клиент → банк «Восход» по deeplink → вебхук /payments/sbp/callback → kaiten://pay/result. Возврат — через API банка в течение 3 дней. Таймаут шлюза 504 ловим ретраем (Sentry S-874).");
        ("103", "KAI", "Онбординг 2.4: требования", "Лена", "2026-11-15", "Экраны: Приветствие → Адрес → Каталог → Первый заказ. 8 из 12 пользователей бросают на шаге адреса, поэтому в 2.5 — автоопределение (KAI-112).");
        ("104", "KAI", "Тест-план релиза 2.4", "Олег", "2026-11-17", "Регресс на стейдже в четверг до фриза. Блокеры: KAI-111 (корзина) и KAI-113 (двойное списание). Кейсы — в Airtable «Тест-кейсы 2.4».");
        ("105", "KAI", "Постмортем: падение корзины на пустом адресе", "Игорь", "2026-11-18", "После миграции профиля у части пользователей address = null. checkout.ts:88 читает address.street без проверки. 312 событий в Sentry (S-881).");
        ("106", "SUP", "Скрипт поддержки: двойное списание", "Олег", "2026-11-16", "Извиниться, проверить платёж в админке, оформить возврат второго списания. Баг KAI-113 чиним к 2.4.");
        ("107", "KAI", "Пуши iOS: чек-лист APNs", "Миша", "2026-11-14", "Новый сертификат APNs, перерегистрация токенов при старте, проверка на iOS 18. Задача MOB-31 в Linear.");
      ]
  in
  let fields (id, space, title, author, updated, _) =
    [ ("id", `String id); ("space", `String space); ("title", `String title); ("author", `String author); ("updated", `String updated) ]
  in
  [
    {
      Tool.name = "getConfluenceSpaces";
      about = "Пространства Confluence.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "spaces",
                   `List
                     (List.map
                        (fun (key, name) ->
                          `Assoc
                            [
                              ("key", `String key);
                              ("name", `String name);
                              ("pages", `Int (List.length (List.filter (fun (_, s, _, _, _, _) -> s = key) !pages)));
                            ])
                        spaces) );
               ]));
    };
    {
      name = "searchConfluenceUsingCql";
      about = "Страницы, где в заголовке или тексте встречается запрос; пустой запрос — все страницы.";
      access = Tool.Reads;
      fields = [ Tool.optional "cql" `String "Текст для поиска, например СБП" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "results",
                   `List
                     (List.filter_map
                        (fun ((_, _, title, _, _, body) as page) -> if searched arguments "cql" [ title; body ] then Some (`Assoc (fields page)) else None)
                        !pages) );
               ]));
    };
    {
      name = "getConfluencePage";
      about = "Страница с текстом.";
      access = Tool.Reads;
      fields = [ Tool.required "pageId" `String "Id страницы, например 101" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "pageId") (fun id ->
              Option.to_result ~none:("Нет страницы " ^ id)
                (Option.map
                   (fun ((_, _, _, _, _, body) as page) -> `Assoc (fields page @ [ ("body", `String body) ]))
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !pages))));
    };
    {
      name = "createConfluencePage";
      about = "Создать страницу в пространстве.";
      access = Tool.Changes;
      fields = [ Tool.required "spaceKey" `String "KAI или SUP"; Tool.required "title" `String "Заголовок"; Tool.required "body" `String "Текст" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "spaceKey") (fun space ->
              Result.bind (Tool.needed arguments "title") (fun title ->
                  Result.map
                    (fun body ->
                      let created = (string_of_int (101 + List.length !pages), space, title, "Вы", "2026-11-18", body) in
                      pages := !pages @ [ created ];
                      `Assoc (fields created @ [ ("body", `String body) ]))
                    (Tool.needed arguments "body"))));
    };
  ]

let figma () =
  let files =
    [
      ( "fK7onb",
        "Кайтен — Онбординг 2.4",
        "2026-11-17T16:40",
        "Лена",
        [
          ("0:1", "Экраны", [ "Приветствие"; "Адрес"; "Автоопределение адреса"; "Каталог"; "Первый заказ" ]);
          ("0:2", "Компоненты", [ "Кнопки"; "Поля ввода"; "Иконки" ]);
        ] );
      ("fP4pay", "Кайтен — Оплата и СБП", "2026-11-12T11:05", "Лена", [ ("0:1", "Чекаут", [ "Корзина"; "Пустой адрес — ошибка"; "Выбор оплаты"; "СБП: переход в банк"; "Успех" ]) ]);
      ("fDS001", "Кайтен — Дизайн-система", "2026-11-03T09:30", "Лена", [ ("0:1", "Токены", [ "Цвета"; "Типографика" ]); ("0:2", "Компоненты", [ "Карточка ресторана"; "Корзина" ]) ]);
    ]
  in
  let comments =
    ref
      [
        ("1", "fK7onb", "Аня", "Шаг с адресом точно нужен до каталога?", "Адрес", "2026-11-17T10:20", `Resolved);
        ("2", "fK7onb", "Лена", "Добавила вариант с автоопределением, см. KAI-112", "Автоопределение адреса", "2026-11-17T10:44", `Open);
        ("3", "fK7onb", "Миша", "Анимация приветствия тяжёлая для старых Android, можно Lottie полегче?", "Приветствие", "2026-11-17T12:10", `Open);
        ("4", "fK7onb", "Олег", "Что показываем, если геолокация запрещена?", "Автоопределение адреса", "2026-11-17T15:02", `Open);
        ("5", "fP4pay", "Игорь", "Банк возвращает нас на kaiten://pay/result — нужен экран ожидания", "СБП: переход в банк", "2026-11-11T14:30", `Open);
        ("6", "fP4pay", "Олег", "Нет состояния для пустого адреса — отсюда KAI-111", "Пустой адрес — ошибка", "2026-11-12T09:15", `Resolved);
        ("7", "fP4pay", "Лена", "Нарисовала экран ошибки адреса, Игорь, глянь", "Пустой адрес — ошибка", "2026-11-12T11:05", `Open);
      ]
  in
  let summary (key, name, modified, editor, _) =
    [ ("key", `String key); ("name", `String name); ("last_modified", `String modified); ("editor", `String editor) ]
  in
  let comment (id, _, author, message, frame, created, status) =
    `Assoc
      [
        ("id", `String id);
        ("author", `String author);
        ("message", `String message);
        ("frame", `String frame);
        ("created_at", `String created);
        ("resolved", `Bool (match status with `Resolved -> true | `Open -> false));
      ]
  in
  let file arguments =
    Result.bind (Tool.needed arguments "file_key") (fun key ->
        Option.to_result ~none:("Нет файла " ^ key) (List.find_opt (fun (k, _, _, _, _) -> k = key) files))
  in
  [
    {
      Tool.name = "get_project_files";
      about = "Файлы проекта «Кайтен».";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("files", `List (List.map (fun f -> `Assoc (summary f)) files)) ]));
    };
    {
      name = "get_file";
      about = "Файл: страницы и фреймы.";
      access = Tool.Reads;
      fields = [ Tool.required "file_key" `String "Ключ файла, например fK7onb" ];
      run =
        (fun arguments ->
          Result.map
            (fun ((_, _, _, _, pages) as f) ->
              `Assoc
                (summary f
                @ [
                    ( "pages",
                      `List (List.map (fun (id, name, frames) -> `Assoc [ ("id", `String id); ("name", `String name); ("frames", strings frames) ]) pages) );
                  ]))
            (file arguments));
    };
    {
      name = "get_comments";
      about = "Комментарии к файлу.";
      access = Tool.Reads;
      fields = [ Tool.required "file_key" `String "Ключ файла" ];
      run =
        (fun arguments ->
          Result.map
            (fun (key, _, _, _, _) ->
              `Assoc [ ("comments", `List (List.filter_map (fun ((_, k, _, _, _, _, _) as c) -> if k = key then Some (comment c) else None) !comments)) ])
            (file arguments));
    };
    {
      name = "post_comment";
      about = "Оставить комментарий к файлу.";
      access = Tool.Changes;
      fields = [ Tool.required "file_key" `String "Ключ файла"; Tool.required "message" `String "Текст"; Tool.optional "frame" `String "Фрейм" ];
      run =
        (fun arguments ->
          Result.bind (file arguments) (fun (key, _, _, _, _) ->
              Result.map
                (fun message ->
                  let posted = (string_of_int (List.length !comments + 1), key, "Вы", message, chosen arguments "frame" "", "2026-11-18T" ^ clock (), `Open) in
                  comments := !comments @ [ posted ];
                  comment posted)
                (Tool.needed arguments "message")));
    };
  ]

let gdrive () =
  let files =
    [
      ("d1", "Кайтен — метрики онбординга (ноябрь)", "application/vnd.google-apps.spreadsheet", "Аня", "2026-11-17T18:20", "Шаг,Пользователи,Конверсия\nПриветствие,12400,100%\nАдрес,9100,73%\nКаталог,7300,59%\nПервый заказ,3900,31%");
      ("d2", "Релиз 2.4 — план выкатки", "application/vnd.google-apps.document", "Аня", "2026-11-17T12:00", "Чт 18:00 — фриз. Пт 10:00 — 10% Android, 12:00 — 50%, 16:00 — 100% при отсутствии новых ошибок в Sentry. iOS — после ревью App Store.");
      ("d3", "СБП — тарифы банка «Восход»", "application/vnd.google-apps.spreadsheet", "Игорь", "2026-11-10T15:45", "Тип,Комиссия\nОплата,0.4%\nВозврат,0 ₽\nЛимит на операцию,1 000 000 ₽");
      ("d4", "Исследование: почему уходят на шаге адреса", "application/vnd.google-apps.document", "Лена", "2026-11-14T11:30", "12 интервью. 8 человек бросили на адресе: долго вводить, путают подъезд. Рекомендация — автоопределение по геолокации (KAI-112).");
      ("d5", "KAI-111 — логи падения корзины", "text/plain", "Олег", "2026-11-18T09:10", "TypeError: Cannot read properties of undefined (reading 'street')\n  at checkout.ts:88\nuser_id=48211 address=null после миграции профиля");
      ("d6", "Ретро спринта 13 — итоги", "application/vnd.google-apps.document", "Аня", "2026-11-14T17:00", "Хорошо: быстро закрыли каталог. Мешало: стейдж падал 3 раза, требования по СБП менялись. Действия: мониторинг стейджа, фриз за сутки до релиза.");
      ("d7", "Кайтен — роадмап 2.5", "application/vnd.google-apps.document", "Аня", "2026-11-16T10:00", "Автоопределение адреса (KAI-112), повтор заказа в один тап (KAI-109), аналитика воронки онбординга (KAI-107).");
    ]
  in
  [
    {
      Tool.name = "gdrive_search";
      about = "Файлы Google Drive, где в названии или тексте встречается запрос.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Текст для поиска" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "files",
                   `List
                     (List.filter_map
                        (fun (id, name, mime, owner, modified, content) ->
                          if searched arguments "query" [ name; content ] then
                            Some
                              (`Assoc
                                 [
                                   ("id", `String id);
                                   ("name", `String name);
                                   ("mime_type", `String mime);
                                   ("owner", `String owner);
                                   ("modified_time", `String modified);
                                 ])
                          else None)
                        files) );
               ]));
    };
    {
      name = "gdrive_read_file";
      about = "Содержимое файла как текст (таблицы — CSV).";
      access = Tool.Reads;
      fields = [ Tool.required "file_id" `String "Id файла, например d1" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "file_id") (fun id ->
              Option.to_result ~none:("Нет файла " ^ id)
                (Option.map
                   (fun (id, name, mime, _, _, content) ->
                     `Assoc [ ("id", `String id); ("name", `String name); ("mime_type", `String mime); ("content", `String content) ])
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) files))));
    };
  ]

let gmail () =
  let emails =
    ref
      [
        ("m1", "App Store Connect <no-reply@apple.com>", "you@kaiten.example", "Кайтен 2.4 (1187): Waiting for Review", "2026-11-18 08:02", "Сборка 2.4 (1187) отправлена на ревью. Обычно ревью занимает до 48 часов.", [ "INBOX"; "UNREAD" ]);
        ("m2", "Банк «Восход» <sbp@voskhod-bank.example>", "you@kaiten.example", "СБП: продовый мерчант-ID выдан", "2026-11-14 16:30", "Допсоглашение подписано. Продовый мерчант-ID: MRC-KAI-0042. Тестовый контур отключим 1 декабря.", [ "INBOX" ]);
        ("m3", "Sentry <noreply@sentry.io>", "you@kaiten.example", "kaiten: 3 новые ошибки за неделю", "2026-11-18 07:00", "TypeError в checkout.ts:88 — 312 событий; PaymentTimeout SBP 504 — 48; Push token is not registered — 1290.", [ "INBOX"; "UNREAD" ]);
        ("m4", "Аня <anya@kaiten.example>", "team@kaiten.example", "План выкатки 2.4", "2026-11-17 12:05", "Команда, план в Google Drive «Релиз 2.4 — план выкатки». Go/no-go сегодня в 17:30, решаем по KAI-111 и KAI-113.", [ "INBOX" ]);
        ("m5", "Артём Ли <owner@vesla-sushi.example>", "you@kaiten.example", "Когда будет оплата через СБП?", "2026-11-17 19:40", "Гости спрашивают про СБП. Мы готовы участвовать в пилоте, договор посмотрели.", [ "INBOX"; "UNREAD" ]);
        ("m6", "Figma <comments@figma.com>", "you@kaiten.example", "Олег прокомментировал «Кайтен — Онбординг 2.4»", "2026-11-17 15:02", "«Что показываем, если геолокация запрещена?» — фрейм «Автоопределение адреса».", [ "INBOX" ]);
        ("m7", "Олег <oleg@kaiten.example>", "team@kaiten.example", "Регресс 2.4: два блокера", "2026-11-18 09:30", "Провалены кейсы: корзина с пустым адресом (KAI-111) и повтор оплаты (KAI-113). Остальное зелёное.", [ "INBOX"; "UNREAD" ]);
        ("m8", "Zoom <no-reply@zoom.us>", "you@kaiten.example", "Запись «Ревью онбординга» готова", "2026-11-17 13:10", "Запись встречи и расшифровка доступны в облаке Zoom.", [ "INBOX" ]);
      ]
  in
  let header (id, from, _, subject, date, body, labels) =
    [ ("id", `String id); ("from", `String from); ("subject", `String subject); ("date", `String date); ("snippet", `String body); ("labels", strings labels) ]
  in
  let full ((_, _, to_, _, _, body, _) as email) = `Assoc (header email @ [ ("to", `String to_); ("body", `String body) ]) in
  [
    {
      Tool.name = "search_emails";
      about = "Письма, где в отправителе, теме или тексте встречается запрос; новые сначала.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Текст для поиска"; Tool.optional "maxResults" `Integer "Сколько писем" ];
      run =
        (fun arguments ->
          let found =
            List.filter (fun (_, from, _, subject, _, body, _) -> searched arguments "query" [ from; subject; body ]) !emails
            |> List.sort (fun (_, _, _, _, a, _, _) (_, _, _, _, b, _, _) -> compare b a)
          in
          let limit = Tool.number arguments "maxResults" ~default:20 in
          Ok (`Assoc [ ("messages", `List (List.filteri (fun i _ -> i < limit) found |> List.map (fun e -> `Assoc (header e)))) ]));
    };
    {
      name = "read_email";
      about = "Письмо целиком.";
      access = Tool.Reads;
      fields = [ Tool.required "messageId" `String "Id письма, например m7" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "messageId") (fun id ->
              Option.to_result ~none:("Нет письма " ^ id) (Option.map full (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !emails))));
    };
    {
      name = "send_email";
      about = "Отправить письмо.";
      access = Tool.Changes;
      fields = [ Tool.required "to" `String "Адрес"; Tool.required "subject" `String "Тема"; Tool.required "body" `String "Текст" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "to") (fun to_ ->
              Result.bind (Tool.needed arguments "subject") (fun subject ->
                  Result.map
                    (fun body ->
                      let sent = ("m" ^ string_of_int (List.length !emails + 1), "you@kaiten.example", to_, subject, "2026-11-18 " ^ clock (), body, [ "SENT" ]) in
                      emails := !emails @ [ sent ];
                      full sent)
                    (Tool.needed arguments "body"))));
    };
  ]

let zoom () =
  let meetings =
    ref
      [
        (85310021, "Стендап Кайтена", "2026-11-18T10:00", 15, "Аня", "Кто что делает, блокеры релиза 2.4.");
        (85310022, "Груминг 2.5", "2026-11-18T15:00", 30, "Аня", "Автоопределение адреса (KAI-112), повтор заказа (KAI-109).");
        (85310023, "Go/no-go релиза 2.4", "2026-11-18T17:30", 30, "Аня", "Статус KAI-111 и KAI-113, ревью App Store, план выкатки.");
        (85310024, "Созвон с банком «Восход» по СБП", "2026-11-19T11:00", 45, "Игорь", "Таймауты шлюза 504, возвраты, переход на прод.");
        (85310025, "Демо онбординга для ресторанов-партнёров", "2026-11-20T14:00", 60, "Лена", "Показать новый онбординг и оплату через СБП пилотным ресторанам.");
      ]
  in
  let recordings =
    [
      (85310011, "Ревью онбординга", "2026-11-17T12:00", 52, "Шаг адреса оставляем до каталога. Автоопределение — в 2.5 (KAI-112). Лена дорисует экран отказа в геолокации.");
      (85310012, "Стендап Кайтена", "2026-11-17T10:00", 14, "Повтор заказа (KAI-109) переносим в 2.5. Игорь берёт KAI-111 первым делом.");
      (85310009, "Ретро спринта 13", "2026-11-14T16:00", 58, "Стейдж падал 3 раза — Игорь настроит мониторинг. Фриз за сутки до релиза.");
    ]
  in
  let fields (id, topic, start, duration, host, _) =
    [
      ("id", `Int id);
      ("topic", `String topic);
      ("start_time", `String start);
      ("duration", `Int duration);
      ("host", `String host);
      ("join_url", `String ("https://zoom.us/j/" ^ string_of_int id));
    ]
  in
  [
    {
      Tool.name = "list_meetings";
      about = "Предстоящие встречи.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("meetings", `List (List.map (fun m -> `Assoc (fields m)) !meetings)) ]));
    };
    {
      name = "get_meeting";
      about = "Встреча с повесткой.";
      access = Tool.Reads;
      fields = [ Tool.required "meetingId" `Integer "Id встречи, например 85310023" ];
      run =
        (fun arguments ->
          Result.bind (needed_number arguments "meetingId") (fun id ->
              Option.to_result ~none:("Нет встречи " ^ string_of_int id)
                (Option.map
                   (fun ((_, _, _, _, _, agenda) as m) -> `Assoc (fields m @ [ ("agenda", `String agenda) ]))
                   (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !meetings))));
    };
    {
      name = "create_meeting";
      about = "Запланировать встречу.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "topic" `String "Тема";
          Tool.required "start_time" `String "Начало, например 2026-11-19T12:00";
          Tool.optional "duration" `Integer "Минут, по умолчанию 30";
          Tool.optional "agenda" `String "Повестка";
        ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "topic") (fun topic ->
              Result.map
                (fun start ->
                  let agenda = chosen arguments "agenda" "" in
                  let created = (85310026 + List.length !meetings, topic, start, Tool.number arguments "duration" ~default:30, "Вы", agenda) in
                  meetings := !meetings @ [ created ];
                  `Assoc (fields created @ [ ("agenda", `String agenda) ]))
                (Tool.needed arguments "start_time")));
    };
    {
      name = "list_recordings";
      about = "Облачные записи прошедших встреч с кратким пересказом.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "recordings",
                   `List
                     (List.map
                        (fun (id, topic, start, duration, summary) ->
                          `Assoc
                            [ ("id", `Int id); ("topic", `String topic); ("start_time", `String start); ("duration", `Int duration); ("summary", `String summary) ])
                        recordings) );
               ]));
    };
  ]

let discord () =
  let channels = [ ("1001", "анонсы", "Новости приложения"); ("1002", "баги", "Нашли баг — пишите сюда"); ("1003", "идеи", "Чего не хватает в Кайтене") ] in
  let messages =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( "1001",
             [
               ("m11", "Аня (Кайтен)", "В пятницу выходит 2.4: оплата через СБП и новый онбординг 🎉", "2026-11-17T12:00");
               ("m12", "Аня (Кайтен)", "Промокод KAITEN-SBP — 200 ₽ на первый заказ через СБП", "2026-11-17T12:05");
             ] );
           ( "1002",
             [
               ("m21", "kira_m", "После обновления бета-сборки корзина вылетает, если адрес не заполнен 😩", "2026-11-18T09:41");
               ("m22", "dimon_ios", "На iOS 18 пуши о статусе заказа не приходят вообще", "2026-11-18T09:55");
               ("m23", "Олег (Кайтен)", "Спасибо! Оба бага известны: KAI-111 и KAI-108, чиним к 2.4", "2026-11-18T10:10");
               ("m24", "petr_r", "Списали дважды при повторной оплате, деньги вернутся?", "2026-11-18T10:32");
               ("m25", "Олег (Кайтен)", "Вернутся, напишите в поддержку в приложении — оформим возврат", "2026-11-18T10:40");
             ] );
           ( "1003",
             [
               ("m31", "kira_m", "Определяйте адрес по геолокации, вбивать каждый раз надоело", "2026-11-16T20:14");
               ("m32", "vasya_k", "Повтор заказа в один тап! Каждую пятницу заказываю одно и то же", "2026-11-16T21:02");
               ("m33", "Лена (Кайтен)", "Автоопределение адреса уже в планах на 2.5 👀", "2026-11-17T10:00");
             ] );
         ])
  in
  let message (id, author, content, timestamp) =
    `Assoc [ ("id", `String id); ("author", `String author); ("content", `String content); ("timestamp", `String timestamp) ]
  in
  let channel arguments =
    Result.bind (Tool.needed arguments "channelId") (fun id -> if Hashtbl.mem messages id then Ok id else Error ("Нет канала " ^ id))
  in
  [
    {
      Tool.name = "get_server_info";
      about = "Сервер бета-тестеров Кайтена и его каналы.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ("name", `String "Кайтен — бета-тестеры");
                 ("member_count", `Int 1342);
                 ( "channels",
                   `List (List.map (fun (id, name, topic) -> `Assoc [ ("id", `String id); ("name", `String name); ("topic", `String topic) ]) channels) );
               ]));
    };
    {
      name = "read_messages";
      about = "Последние сообщения канала, старые сначала.";
      access = Tool.Reads;
      fields = [ Tool.required "channelId" `String "Id канала, например 1002"; Tool.optional "limit" `Integer "Сколько сообщений" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Hashtbl.find messages id in
              let skip = max 0 (List.length all - Tool.number arguments "limit" ~default:50) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (channel arguments));
    };
    {
      name = "send_message";
      about = "Отправить сообщение в канал.";
      access = Tool.Changes;
      fields = [ Tool.required "channelId" `String "Id канала"; Tool.required "message" `String "Текст" ];
      run =
        (fun arguments ->
          Result.bind (channel arguments) (fun id ->
              Result.map
                (fun text ->
                  let all = Hashtbl.find messages id in
                  let sent = (id ^ "-" ^ string_of_int (List.length all + 1), "Вы", text, "2026-11-18T" ^ clock ()) in
                  Hashtbl.replace messages id (all @ [ sent ]);
                  message sent)
                (Tool.needed arguments "message")));
    };
  ]

let telegram () =
  let chats = [ (-1001, "Кайтен — курьеры", "group", 14); (-1002, "Кайтен: релиз 2.4", "group", 3); (5001, "Лена", "private", 1) ] in
  let messages =
    Hashtbl.of_seq
      (List.to_seq
         [
           ( -1001,
             [
               (1, "Диспетчер Света", "Коллеги, сегодня ждём пик с 18 до 21, промо СБП стартует в пятницу", "09:00");
               (2, "Азамат (курьер)", "Опять заказ без адреса, клиент трубку не берёт. №48211", "09:12");
               (3, "Диспетчер Света", "Это баг приложения, разработчики в курсе. Заказ отменяем без штрафа", "09:15");
               (4, "Денис (курьер)", "Подъезд в адресе не указан уже третий раз за день", "11:40");
               (5, "Диспетчер Света", "Передала Лене: на шаге адреса добавят подъезд и автоопределение", "11:52");
             ] );
           ( -1002,
             [
               (1, "Игорь", "KAI-111 воспроизвёл: address = null после миграции профиля, фикс к вечеру", "10:20");
               (2, "Миша", "TestFlight-сборка 1187 залита, пуши на iOS 18 работают у меня на двух девайсах", "11:05");
               (3, "Олег", "KAI-113 всё ещё воспроизводится на повторной оплате, без него не выпускаем", "12:30");
               (4, "Аня", "Ок, на go/no-go в 17:30 решаем по KAI-113", "12:34");
             ] );
           (5001, [ (1, "Лена", "Обновила экран ошибки пустого адреса в Figma, глянь до фриза", "11:05"); (2, "Лена", "И экран отказа в геолокации для KAI-112", "11:07") ]);
         ])
  in
  let message (id, from, text, date) = `Assoc [ ("id", `Int id); ("from", `String from); ("text", `String text); ("date", `String date) ] in
  let chat arguments =
    Result.bind (needed_number arguments "chat_id") (fun id ->
        if Hashtbl.mem messages id then Ok id else Error ("Нет чата " ^ string_of_int id))
  in
  [
    {
      Tool.name = "get_chats";
      about = "Чаты аккаунта.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "chats",
                   `List
                     (List.map
                        (fun (id, title, kind, unread) -> `Assoc [ ("id", `Int id); ("title", `String title); ("type", `String kind); ("unread", `Int unread) ])
                        chats) );
               ]));
    };
    {
      name = "get_messages";
      about = "Последние сообщения чата, старые сначала.";
      access = Tool.Reads;
      fields = [ Tool.required "chat_id" `Integer "Id чата, например -1001"; Tool.optional "limit" `Integer "Сколько сообщений" ];
      run =
        (fun arguments ->
          Result.map
            (fun id ->
              let all = Hashtbl.find messages id in
              let skip = max 0 (List.length all - Tool.number arguments "limit" ~default:50) in
              `Assoc [ ("messages", `List (List.map message (List.filteri (fun i _ -> i >= skip) all))) ])
            (chat arguments));
    };
    {
      name = "send_message";
      about = "Отправить сообщение в чат.";
      access = Tool.Changes;
      fields = [ Tool.required "chat_id" `Integer "Id чата"; Tool.required "message" `String "Текст" ];
      run =
        (fun arguments ->
          Result.bind (chat arguments) (fun id ->
              Result.map
                (fun text ->
                  let all = Hashtbl.find messages id in
                  let sent = (List.length all + 1, "Вы", text, clock ()) in
                  Hashtbl.replace messages id (all @ [ sent ]);
                  message sent)
                (Tool.needed arguments "message")));
    };
  ]

let hubspot () =
  let companies =
    [
      ("501", "Суши «Вёсла»", "Москва", "Артём Ли", "Клиент");
      ("502", "Пиццерия «Тесто»", "Казань", "Мария Гусева", "Клиент");
      ("503", "Бургерная «Гриль-Бро»", "Москва", "Руслан Ахметов", "Клиент");
      ("504", "Хинкальная 108", "Санкт-Петербург", "Нино Гелашвили", "Лид");
      ("505", "Вок «Лапша-Лапша»", "Новосибирск", "Ден Пак", "Клиент");
      ("506", "Пекарня «Булка»", "Москва", "Ольга Белова", "Возможность");
    ]
  in
  let deals =
    ref
      [
        ("901", "Вёсла: пилот СБП", "Договор отправлен", 120000, "501", "Аня", "2026-11-25");
        ("902", "Тесто: пилот СБП", "Переговоры", 80000, "502", "Аня", "2026-11-28");
        ("903", "Гриль-Бро: пилот СБП", "Закрыта успешно", 95000, "503", "Игорь", "2026-11-14");
        ("904", "Хинкальная 108: подключение к Кайтену", "Квалификация", 150000, "504", "Аня", "2026-12-05");
        ("905", "Лапша-Лапша: продление договора", "Договор отправлен", 60000, "505", "Аня", "2026-11-30");
        ("906", "Булка: промо нового онбординга", "Переговоры", 40000, "506", "Лена", "2026-12-01");
        ("907", "Тесто: доставка в новые районы", "Закрыта неудачно", 70000, "502", "Аня", "2026-11-10");
      ]
  in
  let company id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) companies) in
  let deal (id, name, stage, amount, owner_company, owner, close) =
    `Assoc
      [
        ("id", `String id);
        ("name", `String name);
        ("stage", `String stage);
        ("amount", `Int amount);
        ("company", `String (company owner_company));
        ("owner", `String owner);
        ("close_date", `String close);
      ]
  in
  [
    {
      Tool.name = "search_companies";
      about = "Рестораны-партнёры в CRM.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Часть названия или города" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "companies",
                   `List
                     (List.filter_map
                        (fun (id, name, city, contact, stage) ->
                          if searched arguments "query" [ name; city ] then
                            Some
                              (`Assoc
                                 [
                                   ("id", `String id);
                                   ("name", `String name);
                                   ("city", `String city);
                                   ("contact", `String contact);
                                   ("lifecycle_stage", `String stage);
                                   ("deals", `Int (List.length (List.filter (fun (_, _, _, _, c, _, _) -> c = id) !deals)));
                                 ])
                          else None)
                        companies) );
               ]));
    };
    {
      name = "search_deals";
      about = "Сделки; фильтр по стадии.";
      access = Tool.Reads;
      fields = [ Tool.optional "stage" `String "Например «Переговоры»" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [ ("deals", `List (List.filter_map (fun ((_, _, stage, _, _, _, _) as d) -> if matches arguments "stage" stage then Some (deal d) else None) !deals)) ]));
    };
    {
      name = "update_deal";
      about = "Перевести сделку на другую стадию или сменить ответственного.";
      access = Tool.Changes;
      fields = [ Tool.required "dealId" `String "Id сделки, например 901"; Tool.optional "stage" `String "Новая стадия"; Tool.optional "owner" `String "Ответственный" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "dealId") (fun id ->
              Option.to_result ~none:("Нет сделки " ^ id)
                (Option.map
                   (fun (i, name, stage, amount, owner_company, owner, close) ->
                     let updated = (i, name, chosen arguments "stage" stage, amount, owner_company, chosen arguments "owner" owner, close) in
                     deals := List.map (fun ((other, _, _, _, _, _, _) as d) -> if other = id then updated else d) !deals;
                     deal updated)
                   (List.find_opt (fun (i, _, _, _, _, _, _) -> i = id) !deals))));
    };
  ]

let zendesk () =
  let tickets =
    ref
      [
        (4101, "Приложение вылетает в корзине", "Открыт", "Срочный", "Кира Морозова", "Олег", "2026-11-18T09:44", "KAI-111", "Добавляю еду в корзину, жму «Оформить» — приложение закрывается. Адрес в профиле почему-то пустой.");
        (4102, "Не приходят уведомления о заказе", "Открыт", "Высокий", "Дмитрий Ким", "Миша", "2026-11-18T09:58", "KAI-108", "iPhone 15, iOS 18.1. Уведомления включены, но о статусе заказа ничего не приходит.");
        (4103, "Списали деньги два раза", "Ожидание", "Срочный", "Пётр Романов", "Игорь", "2026-11-18T10:35", "KAI-113", "Оплата не прошла с первого раза, нажал ещё раз — списали 1 340 ₽ дважды.");
        (4104, "Можно оплатить через СБП?", "Решён", "Низкий", "Алина Сафина", "Аня", "2026-11-16T14:20", "KAI-104", "Хочу платить через СБП, картой неудобно.");
        (4105, "Каждый раз ввожу адрес заново", "Новый", "Обычный", "Ольга Белова", "Лена", "2026-11-17T19:05", "KAI-112", "Почему нельзя определить адрес по геолокации? Курьеры путают подъезд.");
        (4106, "Промокод KAITEN-SBP не применяется", "Открыт", "Обычный", "Максим Орлов", "Олег", "2026-11-18T08:30", "", "Ввожу промокод, пишет «недействителен». Оплачиваю картой.");
        (4107, "Не могу пройти онбординг, «Далее» серая", "Новый", "Высокий", "Сергей Волков", "Лена", "2026-11-18T07:50", "KAI-105", "Бета-версия. На втором экране кнопка «Далее» неактивна, если не дать доступ к геолокации.");
        (4108, "Курьер не нашёл адрес", "Решён", "Обычный", "Ирина Котова", "Олег", "2026-11-15T21:10", "", "Заказ привезли через час, курьер не нашёл подъезд.");
      ]
  in
  let comments =
    Hashtbl.of_seq
      (List.to_seq
         [
           (4101, [ ("Олег", "Спасибо, воспроизвели. Исправление выйдет в версии 2.4 в пятницу.") ]);
           (4103, [ ("Игорь", "Второе списание вернём в течение 3 дней."); ("Пётр Романов", "Жду, спасибо.") ]);
           (4104, [ ("Аня", "Оплата через СБП появится в пятницу в версии 2.4!") ]);
           (4106, [ ("Олег", "Промокод действует только при оплате через СБП, проверьте способ оплаты.") ]);
         ])
  in
  let fields (id, subject, status, priority, requester, assignee, created, jira, _) =
    [
      ("id", `Int id);
      ("subject", `String subject);
      ("status", `String status);
      ("priority", `String priority);
      ("requester", `String requester);
      ("assignee", `String assignee);
      ("created_at", `String created);
      ("jira", `String jira);
    ]
  in
  let full ((id, _, _, _, _, _, _, _, description) as ticket) =
    `Assoc
      (fields ticket
      @ [
          ("description", `String description);
          ( "comments",
            `List
              (List.map
                 (fun (author, body) -> `Assoc [ ("author", `String author); ("body", `String body) ])
                 (Option.value ~default:[] (Hashtbl.find_opt comments id))) );
        ])
  in
  let found arguments =
    Result.bind (needed_number arguments "ticket_id") (fun id ->
        Option.to_result ~none:("Нет тикета " ^ string_of_int id) (List.find_opt (fun (i, _, _, _, _, _, _, _, _) -> i = id) !tickets))
  in
  [
    {
      Tool.name = "get_tickets";
      about = "Тикеты поддержки; фильтр по статусу.";
      access = Tool.Reads;
      fields = [ Tool.optional "status" `String "Новый, Открыт, Ожидание, Решён" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "tickets",
                   `List
                     (List.filter_map
                        (fun ((_, _, status, _, _, _, _, _, _) as t) -> if matches arguments "status" status then Some (`Assoc (fields t)) else None)
                        !tickets) );
               ]));
    };
    {
      name = "get_ticket";
      about = "Тикет с описанием и комментариями.";
      access = Tool.Reads;
      fields = [ Tool.required "ticket_id" `Integer "Номер тикета, например 4101" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "update_ticket";
      about = "Сменить статус, приоритет или исполнителя тикета.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "ticket_id" `Integer "Номер тикета";
          Tool.optional "status" `String "Новый статус";
          Tool.optional "priority" `String "Срочный, Высокий, Обычный, Низкий";
          Tool.optional "assignee" `String "Исполнитель";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, subject, status, priority, requester, assignee, created, jira, description) ->
              let updated =
                ( id,
                  subject,
                  chosen arguments "status" status,
                  chosen arguments "priority" priority,
                  requester,
                  chosen arguments "assignee" assignee,
                  created,
                  jira,
                  description )
              in
              tickets := List.map (fun ((other, _, _, _, _, _, _, _, _) as t) -> if other = id then updated else t) !tickets;
              full updated)
            (found arguments));
    };
    {
      name = "create_ticket_comment";
      about = "Ответить в тикете.";
      access = Tool.Changes;
      fields = [ Tool.required "ticket_id" `Integer "Номер тикета"; Tool.required "comment" `String "Текст ответа" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun ((id, _, _, _, _, _, _, _, _) as ticket) ->
              Result.map
                (fun body ->
                  Hashtbl.replace comments id (Option.value ~default:[] (Hashtbl.find_opt comments id) @ [ ("Вы", body) ]);
                  full ticket)
                (Tool.needed arguments "comment")));
    };
  ]

let intercom () =
  let contacts =
    [
      ("u1", "Кира Морозова", "kira.m@mail.example", "Москва", 23);
      ("u2", "Дмитрий Ким", "dkim@post.example", "Москва", 41);
      ("u3", "Пётр Романов", "p.romanov@inbox.example", "Казань", 7);
      ("u4", "Алина Сафина", "alina.s@mail.example", "Казань", 12);
      ("u5", "Ольга Белова", "belova.o@post.example", "Санкт-Петербург", 58);
      ("u6", "Сергей Волков", "volkov.s@inbox.example", "Новосибирск", 0);
    ]
  in
  let conversations =
    ref
      [
        ("215", "u1", "Корзина вылетает", "open", "2026-11-18T09:50", [ ("Кира Морозова", "Корзина закрывается при оформлении", "09:41"); ("Олег", "Это известный баг KAI-111, исправим в пятницу", "09:50") ]);
        ("216", "u3", "Двойное списание", "open", "2026-11-18T10:40", [ ("Пётр Романов", "Списали два раза по 1 340 ₽", "10:32"); ("Игорь", "Вернём второе списание за 3 дня", "10:40") ]);
        ("217", "u2", "Пуши не приходят", "snoozed", "2026-11-18T10:05", [ ("Дмитрий Ким", "Нет уведомлений о статусе заказа на iPhone", "09:58"); ("Миша", "Фикс в 2.4, напомним после релиза", "10:05") ]);
        ("218", "u4", "Как оплатить через СБП?", "closed", "2026-11-16T14:30", [ ("Алина Сафина", "Где кнопка СБП?", "14:20"); ("Аня", "Появится в версии 2.4 в пятницу", "14:30") ]);
        ("219", "u5", "Адрес каждый раз заново", "open", "2026-11-17T19:05", [ ("Ольга Белова", "Почему нельзя запомнить адрес или определить его по геолокации?", "19:05") ]);
        ("220", "u6", "Онбординг: «Далее» не нажимается", "open", "2026-11-18T07:55", [ ("Сергей Волков", "Застрял на втором экране, кнопка серая", "07:50"); ("Лена", "Пропустите доступ к геолокации и введите адрес вручную", "07:55") ]);
      ]
  in
  let name id = Option.fold ~none:"" ~some:(fun (_, name, _, _, _) -> name) (List.find_opt (fun (i, _, _, _, _) -> i = id) contacts) in
  let header (id, contact, title, state, updated, _) =
    [ ("id", `String id); ("contact", `String (name contact)); ("title", `String title); ("state", `String state); ("updated_at", `String updated) ]
  in
  let full ((_, _, _, _, _, parts) as conversation) =
    `Assoc
      (header conversation
      @ [
          ( "parts",
            `List (List.map (fun (author, body, time) -> `Assoc [ ("author", `String author); ("body", `String body); ("created_at", `String time) ]) parts) );
        ])
  in
  let found arguments =
    Result.bind (Tool.needed arguments "id") (fun id ->
        Option.to_result ~none:("Нет диалога " ^ id) (List.find_opt (fun (i, _, _, _, _, _) -> i = id) !conversations))
  in
  [
    {
      Tool.name = "search_conversations";
      about = "Диалоги в чате приложения; фильтр по состоянию.";
      access = Tool.Reads;
      fields = [ Tool.optional "state" `String "open, snoozed или closed" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "conversations",
                   `List
                     (List.filter_map
                        (fun ((_, _, _, state, _, parts) as c) ->
                          if matches arguments "state" state then
                            Some
                              (`Assoc
                                 (header c @ [ ("last_message", `String (List.fold_left (fun _ (_, body, _) -> body) "" parts)) ]))
                          else None)
                        !conversations) );
               ]));
    };
    {
      name = "get_conversation";
      about = "Диалог со всеми репликами.";
      access = Tool.Reads;
      fields = [ Tool.required "id" `String "Id диалога, например 215" ];
      run = (fun arguments -> Result.map full (found arguments));
    };
    {
      name = "search_contacts";
      about = "Пользователи приложения.";
      access = Tool.Reads;
      fields = [ Tool.optional "query" `String "Часть имени, почты или города" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "contacts",
                   `List
                     (List.filter_map
                        (fun (id, name, email, city, orders) ->
                          if searched arguments "query" [ name; email; city ] then
                            Some (`Assoc [ ("id", `String id); ("name", `String name); ("email", `String email); ("city", `String city); ("orders", `Int orders) ])
                          else None)
                        contacts) );
               ]));
    };
    {
      name = "reply_to_conversation";
      about = "Ответить в диалоге.";
      access = Tool.Changes;
      fields = [ Tool.required "id" `String "Id диалога"; Tool.required "body" `String "Текст ответа" ];
      run =
        (fun arguments ->
          Result.bind (found arguments) (fun (id, contact, title, state, _, parts) ->
              Result.map
                (fun body ->
                  let time = clock () in
                  let replied = (id, contact, title, state, "2026-11-18T" ^ time, parts @ [ ("Вы", body, time) ]) in
                  conversations := List.map (fun ((other, _, _, _, _, _) as c) -> if other = id then replied else c) !conversations;
                  full replied)
                (Tool.needed arguments "body")));
    };
  ]

let airtable () =
  let tables =
    [
      ("tblTests", "Тест-кейсы 2.4", [ "Кейс"; "Задача"; "Платформа"; "Статус"; "Тестировщик" ]);
      ("tblPilots", "Рестораны-пилоты СБП", [ "Ресторан"; "Город"; "Статус"; "Ответственный"; "Запуск" ]);
    ]
  in
  let records =
    ref
      (List.map
         (fun (table, id, values) ->
           (table, id, "2026-11-16", List.combine (Option.fold ~none:[] ~some:(fun (_, _, names) -> names) (List.find_opt (fun (t, _, _) -> t = table) tables)) values))
         [
           ("tblTests", "rec01", [ "Оплата через СБП: успешный сценарий"; "KAI-104"; "iOS и Android"; "Пройден"; "Олег" ]);
           ("tblTests", "rec02", [ "СБП: возврат денег"; "KAI-104"; "Android"; "Пройден"; "Олег" ]);
           ("tblTests", "rec03", [ "Повтор оплаты не списывает дважды"; "KAI-113"; "iOS и Android"; "Провален"; "Олег" ]);
           ("tblTests", "rec04", [ "Корзина с пустым адресом"; "KAI-111"; "iOS и Android"; "Провален"; "Олег" ]);
           ("tblTests", "rec05", [ "Пуш о статусе заказа на iOS 18"; "KAI-108"; "iOS"; "Заблокирован"; "Миша" ]);
           ("tblTests", "rec06", [ "Онбординг: четыре экрана"; "KAI-105"; "iOS и Android"; "В процессе"; "Олег" ]);
           ("tblTests", "rec07", [ "Фильтр каталога по кухне"; "KAI-101"; "iOS и Android"; "Пройден"; "Олег" ]);
           ("tblPilots", "rec11", [ "Суши «Вёсла»"; "Москва"; "Договор"; "Аня"; "2026-11-25" ]);
           ("tblPilots", "rec12", [ "Пиццерия «Тесто»"; "Казань"; "Переговоры"; "Аня"; "2026-11-28" ]);
           ("tblPilots", "rec13", [ "Бургерная «Гриль-Бро»"; "Москва"; "Подключён"; "Игорь"; "2026-11-20" ]);
           ("tblPilots", "rec14", [ "Хинкальная 108"; "Санкт-Петербург"; "Квалификация"; "Аня"; "2026-12-05" ]);
           ("tblPilots", "rec15", [ "Пекарня «Булка»"; "Москва"; "Ждёт СБП"; "Лена"; "2026-12-01" ]);
         ])
  in
  let record (_, id, created, values) =
    `Assoc [ ("id", `String id); ("createdTime", `String created); ("fields", `Assoc (List.map (fun (name, value) -> (name, `String value)) values)) ]
  in
  let table arguments =
    Result.bind (Tool.needed arguments "tableId") (fun id ->
        Option.to_result ~none:("Нет таблицы " ^ id) (List.find_opt (fun (t, _, _) -> t = id) tables))
  in
  [
    {
      Tool.name = "list_tables";
      about = "Таблицы базы «Кайтен: релиз 2.4».";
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
                        (fun (id, name, names) ->
                          `Assoc
                            [
                              ("id", `String id);
                              ("name", `String name);
                              ("fields", strings names);
                              ("records", `Int (List.length (List.filter (fun (t, _, _, _) -> t = id) !records)));
                            ])
                        tables) );
               ]));
    };
    {
      name = "list_records";
      about = "Записи таблицы; можно отфильтровать по значению поля «Статус».";
      access = Tool.Reads;
      fields = [ Tool.required "tableId" `String "Id таблицы, например tblTests"; Tool.optional "status" `String "Значение поля «Статус»" ];
      run =
        (fun arguments ->
          Result.map
            (fun (id, _, _) ->
              `Assoc
                [
                  ( "records",
                    `List
                      (List.filter_map
                         (fun ((t, _, _, values) as r) ->
                           if t = id && matches arguments "status" (Option.value ~default:"" (List.assoc_opt "Статус" values)) then Some (record r) else None)
                         !records) );
                ])
            (table arguments));
    };
    {
      name = "create_record";
      about = "Добавить запись; fields — объект «поле: строка».";
      access = Tool.Changes;
      fields = [ Tool.required "tableId" `String "Id таблицы"; Tool.required "fields" `Object "Например {\"Кейс\": \"…\", \"Статус\": \"В процессе\"}" ];
      run =
        (fun arguments ->
          Result.bind (table arguments) (fun (id, _, names) ->
              match Yojson.Safe.Util.member "fields" arguments with
              | `Assoc given ->
                  let values =
                    List.filter_map (fun name -> Option.map (fun value -> (name, value)) (Option.bind (List.assoc_opt name given) Yojson.Safe.Util.to_string_option)) names
                  in
                  let created = (id, Printf.sprintf "rec%02d" (List.length !records + 21), "2026-11-18", values) in
                  records := !records @ [ created ];
                  Ok (record created)
              | _ -> Error "Нужен аргумент fields — объект"));
    };
  ]

(** Demo servers; each entry is a server name for [teaide-mcp NAME] and its tools. *)
let servers : (string * (unit -> Tool.t list)) list =
  [
    ("linear", linear);
    ("asana", asana);
    ("trello", trello);
    ("confluence", confluence);
    ("figma", figma);
    ("gdrive", gdrive);
    ("gmail", gmail);
    ("zoom", zoom);
    ("discord", discord);
    ("telegram", telegram);
    ("hubspot", hubspot);
    ("zendesk", zendesk);
    ("intercom", intercom);
    ("airtable", airtable);
  ]
