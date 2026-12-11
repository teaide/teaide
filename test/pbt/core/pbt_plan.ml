open QCheck2

let g113 = "можешь сделать виджет чтобы можно было подключиться к локальной бд и видеть таблицы"

let g213 =
  "The project is **sqlgg** (README: \"sqlgg: SQL Guided (code) Generator\", an OCaml SQL query parser and code generator, \
   installed with `opam install sqlgg`).\n\n\
   Its top level has 15 entries:\n\n\
   - Build and packaging: `dune`, `dune-project`, `sqlgg.opam`, `sqlgg-lsp.opam`, `Makefile`, `appveyor.yml`\n\
   - Docs: `README.md`, `TODO`, `changelog`, `LICENSE`\n\
   - Other: `cgi.f`, `links`, `run_test`, `startlocal`, `top`\n\n\
   None of the project's `*.md` files mentions \"стоп\", \"stop goal\" or \"halt\". It is a request to stop.\n\n\
   The plan has no parts, and no agent is dispatched.\n"

let upper text =
  let buffer = Buffer.create (String.length text) in
  let n = String.length text in
  let rec walk i =
    match (i < n, i + 1 < n) with
    | false, _ -> ()
    | true, true when text.[i] = '\xD0' && Char.code text.[i + 1] >= 0xB0 && Char.code text.[i + 1] <= 0xBF ->
        Buffer.add_string buffer (Printf.sprintf "\xD0%c" (Char.chr (Char.code text.[i + 1] - 0x20)));
        walk (i + 2)
    | true, true when text.[i] = '\xD1' && Char.code text.[i + 1] >= 0x80 && Char.code text.[i + 1] <= 0x8F ->
        Buffer.add_string buffer (Printf.sprintf "\xD0%c" (Char.chr (Char.code text.[i + 1] + 0x20)));
        walk (i + 2)
    | true, _ ->
        Buffer.add_char buffer (Char.uppercase_ascii text.[i]);
        walk (i + 1)
  in
  walk 0;
  Buffer.contents buffer

let route text =
  match Route.hinted Stock text with
  | Workspace { place = Personal; surface = Widget } -> "workspace widget"
  | Workspace { place = Shared; surface = Widget } -> "shared widget"
  | Workspace { place = Personal; surface = Layer } -> "workspace layer"
  | Workspace { place = Shared; surface = Layer } -> "shared layer"
  | Workspace { place = Personal; surface = Arrangement } -> "workspace arrangement"
  | Workspace { place = Shared; surface = Arrangement } -> "shared arrangement"
  | Project -> "project"
  | Unclear -> "unclear"

let filler = [ "please"; "make"; "a"; "small"; "that"; "shows"; "the"; "tables"; "сделай"; "чтобы"; "видеть"; "красивый"; "for"; "me"; "quickly"; "нужен" ]
let surfaces = [ "widget"; "виджет"; "panel"; "панель"; "Widget"; "Виджет" ]
let codes = [ "test"; "тесты"; "fix"; "почини"; "refactor"; "lib/sql.ml"; "cram"; "migration"; "build" ]

let sentence ~with_ =
  Gen.(map2 (fun words extra -> String.concat " " (words @ extra)) (list_size (int_range 0 6) (oneof_list filler)) (flatten_list (List.map oneof_list with_)))

let chars text = String.fold_left (fun count c -> if Char.code c land 0xC0 = 0x80 then count else count + 1) 0 text
let ticks text = String.fold_left (fun count c -> if c = '`' then count + 1 else count) 0 text

let utf8_whole text =
  let n = String.length text in
  let rec at i =
    if i >= n then true
    else
      let c = Char.code text.[i] in
      let width = if c < 0x80 then 1 else if c land 0xE0 = 0xC0 then 2 else if c land 0xF0 = 0xE0 then 3 else if c land 0xF8 = 0xF0 then 4 else 0 in
      width > 0 && i + width <= n && List.for_all (fun k -> Char.code text.[i + k] land 0xC0 = 0x80) (List.init (width - 1) (fun k -> k + 1)) && at (i + width)
  in
  at 0

let briefs =
  let open Gen in
  let word = oneof [ oneof_list [ "Add"; "the"; "`sqlgg-dbinfo`"; "под"; "`tools/dbinfo/`"; "JSON"; "контракт"; "table"; "and"; "a"; "test" ]; Pbt.utf8 ] in
  map2
    (fun words punct -> String.concat " " words ^ punct)
    (list_size (int_range 1 30) word)
    (oneof_list [ ""; "."; ": and more"; " (dune, using sqlite3)" ])

let task_json (title, brief) = `Assoc [ ("title", `String title); ("brief", `String brief) ]

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"the sqlgg sentences and the demo goals route where they belong" ~count:1 Gen.unit (fun () ->
          let cases =
            [
              (g113, "workspace widget");
              ("давай сделаем виджет который создает в IDE прям змейку чтобы отвлечться поиграть", "workspace widget");
              ("fix the bug in lib/sql.ml", "project");
              ("make a 2048 widget for the IDE", "workspace widget");
              ("сделай виджет 2048 для команды", "shared widget");
              ("add a cram test for the dialect parser", "project");
              ("Fix the posts API crash after the Prisma migration", "project");
              ("Add a /health route with a test", "project");
              ("Add a newsletter widget to the landing page", "unclear");
              ("add a shortcut that opens the terminal in TeaIDE", "workspace layer");
              ("стоп", "unclear");
              ("Profile the posts API", "unclear");
              ("сделай видже с todomvc", "workspace widget");
              ("сделай виджеты для тудушек", "workspace widget");
              ("make a widjet with a clock", "workspace widget");
              ("make a wdiget with a clock", "workspace widget");
              ("покажи видео про миграцию", "project");
              ("move the explorer right", "workspace arrangement");
              ("hide the bottom panel", "workspace arrangement");
              ("put Sentry issues next to the diff", "workspace arrangement");
              ("make a layout for review: diff in the middle, queue on the left, tests below", "workspace arrangement");
              ("save the current layout as Отладка", "workspace arrangement");
              ("show my layouts", "workspace arrangement");
              ("delete the Отладка layout", "workspace arrangement");
              ("switch to Live tiles", "workspace arrangement");
              ("add the Snake widget to the left rail", "workspace arrangement");
              ("перенеси проводник вправо", "workspace arrangement");
              ("спрячь нижнюю панель", "workspace arrangement");
              ("сохрани раскладку как Отладка", "workspace arrangement");
              ("fix the bug in the terminal output parser", "project");
              ("make a widget that shows the terminal's last command", "workspace widget");
              ("Build todomvc widget", "workspace widget");
              ("Make me a widget with the game 2048", "workspace widget");
              ("widget: a 2048 game", "workspace widget");
              ("widget: a test runner for the dialect parser", "workspace widget");
              ("Widget: todomvc", "workspace widget");
              ("build the dialect parser", "project");
              ("fix the build of the widget", "unclear");
              ( "A widget that connects to a local SQLite database and shows its tables. The database is /private/tmp/acc/shop.db",
                "workspace widget" );
              ("make me a widget that runs the tests of lib/sql.ml", "workspace widget");
              ("fix the widget that shows the tests", "unclear");
            ]
          in
          List.for_all (fun (text, wanted) -> route text = wanted || Test.fail_reportf "%s routes %s, not %s" text (route text) wanted) cases);
      Test.make ~name:"a widget asked with a typo (one letter dropped, added, changed or two swapped) or by its stem is still a widget" ~count ~print:Fun.id
        Gen.(
          oneof_list [ "widget"; "виджет" ] >>= fun hint ->
          let letters =
            let rec go at found =
              if at >= String.length hint then List.rev found
              else
                let decoded = String.get_utf_8_uchar hint at in
                let length = Uchar.utf_decode_length decoded in
                go (at + length) (String.sub hint at length :: found)
            in
            go 0 []
          in
          let n = List.length letters in
          let joined = String.concat "" in
          let typed =
            oneof
              [
                map (fun at -> joined (List.filteri (fun i _ -> i <> at) letters)) (int_range 1 (n - 1));
                map2 (fun at extra -> joined (List.concat (List.mapi (fun i letter -> if i = at then [ letter; extra ] else [ letter ]) letters))) (int_range 0 (n - 1)) (oneof_list [ "e"; "t"; "е"; "т" ]);
                map (fun at -> joined (List.mapi (fun i letter -> if i = at then List.nth letters (at + 1) else if i = at + 1 then List.nth letters at else letter) letters)) (int_range 1 (n - 2));
                map (fun cut -> joined (List.filteri (fun i _ -> i < cut) letters)) (int_range 4 n);
              ]
          in
          map2 (fun words word -> String.concat " " (words @ [ word ])) (list_size (int_range 0 4) (oneof_list [ "please"; "make"; "a"; "сделай"; "мне"; "нужен" ])) typed)
        (fun text -> route text = "workspace widget" || Test.fail_reportf "routed %s" (route text));
      Test.make ~name:"asking to move, show, hide, save or switch a part of the IDE is an arrangement of it; code words with its parts and no such verb are not"
        ~count ~print:Fun.id
        Gen.(
          oneof
            [
              map3
                (fun verb part side -> String.concat " " [ verb; "the"; part; side ])
                (oneof_list [ "move"; "put"; "hide"; "show"; "dock"; "перенеси"; "спрячь"; "покажи" ])
                (oneof_list [ "explorer"; "terminal"; "bottom panel"; "sidebar"; "diff"; "проводник"; "терминал"; "панель" ])
                (oneof_list [ ""; "right"; "left"; "away"; "вправо"; "слева"; "please" ]);
              map2 (fun code part -> String.concat " " [ code; "the"; part ]) (oneof_list [ "fix"; "refactor"; "почини"; "add a test for" ]) (oneof_list [ "explorer"; "terminal"; "diff"; "editor" ]);
            ])
        (fun text ->
          let placed = List.exists (fun verb -> String.starts_with ~prefix:(verb ^ " ") text) [ "move"; "put"; "hide"; "show"; "dock"; "перенеси"; "спрячь"; "покажи" ] in
          match (placed, route text) with
          | true, "workspace arrangement" -> true
          | false, ("project" | "unclear") -> true
          | _, routed -> Test.fail_reportf "%s routes %s" text routed);
      Test.make ~name:"every phrasing of an ask to make a widget routes to the widget maker in the person's layer, never to the planner" ~count
        ~print:Fun.id
        Gen.(
          let name =
            oneof
              [
                oneof_list [ "todomvc"; "2048"; "snake"; "tetris"; "clock"; "weather"; "pomodoro"; "sudoku"; "kanban"; "Minesweeper"; "chess"; "notes"; "змейка" ];
                map (fun syllables -> String.concat "" syllables) (list_size (int_range 2 3) (oneof_list [ "ko"; "lu"; "mi"; "zo"; "ta"; "ri"; "ve"; "nu"; "sa" ]));
              ]
          and verb = oneof_list [ "make"; "build"; "create"; "write"; "generate"; "Make"; "Build"; "сделай"; "создай"; "напиши"; "нарисуй" ]
          and polite = oneof_list [ ""; "please"; "can you"; "could you"; "I want you to"; "пожалуйста" ]
          and whom = oneof_list [ ""; "me"; "for me"; "мне" ]
          and article = oneof_list [ ""; "a"; "an"; "the"; "one"; "my"; "new" ]
          and noun = oneof_list [ "widget"; "widgets"; "Widget"; "виджет"; "виджеты" ]
          and cased = oneof_list [ Fun.id; String.capitalize_ascii; upper ] in
          let words parts = List.filter (fun word -> word <> "") parts in
          let asked =
            oneof
              [
                map (fun ((polite, verb, whom, article), (name, noun)) -> words [ polite; verb; whom; article; name; noun ]) (pair (quad polite verb whom article) (pair name noun));
                map (fun ((polite, verb, whom, article), (name, noun)) -> words [ polite; verb; whom; article; noun; name ]) (pair (quad polite verb whom article) (pair name noun));
                map3
                  (fun (polite, verb, whom, article) (name, noun) linked -> words [ polite; verb; whom; article; noun; linked; name ])
                  (quad polite verb whom article) (pair name noun)
                  (oneof_list [ "with the game"; "called"; "named"; "for"; "about"; "with"; "showing"; "с игрой" ]);
                map3 (fun (article, name, noun) verb tail -> words [ article; name; noun ^ ","; verb; "it"; tail ]) (triple article name noun) verb (oneof_list [ ""; "please"; "now" ]);
              ]
          in
          map2 (fun cased asked -> cased (String.concat " " asked)) cased asked)
        (fun text -> route text = "workspace widget" || Test.fail_reportf "routed %s" (route text));
      Test.make ~name:"a widget asked as \"a widget that ...\" or made with a verb is a widget, whatever data, paths or code words follow" ~count
        ~print:Fun.id
        Gen.(
          let tail =
            map (String.concat " ")
              (list_size (int_range 1 8)
                 (oneof_list
                    [
                      "connects"; "to"; "a"; "local"; "SQLite"; "database"; "Postgres"; "shows"; "its"; "tables"; "/tmp/shop.db"; "lib/sql.ml"; "test"; "tests";
                      "fix"; "build"; "migration"; "the"; "rows"; "бд"; "таблицы"; "подключается"; "к"; "базе";
                    ]))
          and opening =
            oneof
              [
                oneof_list [ "a widget that"; "A widget which"; "widget that"; "my widget showing"; "виджет который"; "Виджет, который"; "новый виджет чтобы" ];
                map2 (fun verb whom -> String.concat " " (List.filter (( <> ) "") [ verb; whom; "a widget that" ])) (oneof_list [ "make"; "build"; "Create"; "сделай" ]) (oneof_list [ ""; "me"; "мне" ]);
              ]
          in
          map2 (fun opening tail -> opening ^ " " ^ tail) opening tail)
        (fun text -> route text = "workspace widget" || Test.fail_reportf "routed %s" (route text));
      Test.make ~name:"routing ignores letter case, Latin and Cyrillic" ~count ~print:Fun.id
        Gen.(oneof [ sentence ~with_:[ surfaces ]; sentence ~with_:[ codes ]; sentence ~with_:[ surfaces; codes ] ])
        (fun text -> route (upper text) = route text);
      Test.make
        ~name:"a surface of the IDE and no code is the workspace; code and no surface is the project; both are unclear; build next to a surface is the verb that makes it, not code"
        ~count ~print:Fun.id
        Gen.(oneof [ sentence ~with_:[ surfaces ]; sentence ~with_:[ codes ]; sentence ~with_:[ surfaces; codes ] ])
        (fun text ->
          let named words = List.exists (fun word -> List.mem word (String.split_on_char ' ' text)) words in
          match (named surfaces, named (List.filter (fun code -> code <> "build" || not (named surfaces)) codes), route text) with
          | true, false, "workspace widget" | false, true, "project" | true, true, "unclear" -> true
          | _, _, routed -> Test.fail_reportf "routed %s" routed);
      Test.make ~name:"a fallback title is short, whole and balanced, and the brief's own words" ~count ~print:Fun.id briefs (fun brief ->
          let title = Plan.Task.title_of brief in
          let plain = String.concat "" (String.split_on_char '`' title) in
          let words =
            String.split_on_char ' '
              (String.map (function '\n' | '\t' | '\r' | '\012' -> ' ' | c -> c) (String.concat "" (String.split_on_char '`' brief)))
          in
          (title <> "" || String.trim brief = "")
          && chars title <= 41
          && ticks title mod 2 = 0
          && utf8_whole title
          && List.for_all
               (fun word ->
                 let word = if String.ends_with ~suffix:"…" word then String.sub word 0 (String.length word - String.length "…") else word in
                 word = "" || List.exists (fun known -> String.starts_with ~prefix:word known || word = known) words)
               (String.split_on_char ' ' plain)
          || Test.fail_reportf "title %S" title);
      Test.make ~name:"the sqlgg briefs get their labels as titles" ~count:1 Gen.unit (fun () ->
          List.map Plan.Task.title_of
            [
              "Data source: add an OCaml executable `sqlgg-dbinfo` under `tools/dbinfo/` (dune, using the `sqlite3` …";
              "Widget: build a TeaIDE workspace-pack widget \"Database\" in `widgets/db-browser/`";
              "Docs and wiring: add `doc/db-browser.md`";
            ]
          = [ "Data source"; "Widget"; "Docs and wiring" ]);
      Test.make ~name:"prose is never a plan: g213's bullets give no task" ~count:1 Gen.unit (fun () ->
          match Plan.read g213 with Error Unfenced -> true | _ -> Test.fail_report "g213 became a plan");
      Test.make ~name:"a typed plan reads back as the tasks it lists, and more than one needs its reason" ~count
        Gen.(pair (list_size (int_range 1 4) (pair (oneof_list [ "Data source"; "Widget"; "Docs"; "Тесты" ]) briefs)) (option (oneof_list [ "they are independent" ])))
        (fun (tasks, split) ->
          let answer =
            "Here is the plan.\n\n```json\n"
            ^ Yojson.Safe.pretty_to_string
                (`Assoc
                  ([ ("target", `String "project"); ("tasks", `List (List.map task_json tasks)) ]
                  @ Option.fold ~none:[] ~some:(fun why -> [ ("split", `String why) ]) split))
            ^ "\n```\n"
          in
          let briefs_of plan = List.map (fun (task : Plan.Task.t) -> (task.title, task.brief)) (Plan.tasks plan) in
          let blank = List.exists (fun (_, brief) -> String.trim brief = "") tasks in
          match (Plan.read answer, tasks, split) with
          | Error (Missing "brief"), _, _ when blank -> true
          | Ok (One task), [ (title, brief) ], _ -> task.title = title && task.brief = String.trim brief
          | Ok (Split { why; _ } as plan), _ :: _ :: _, Some reason ->
              why = reason && List.map fst (briefs_of plan) = List.map fst tasks
          | Error Unexplained, _ :: _ :: _, None -> true
          | _ -> Test.fail_report "read otherwise");
      Test.make ~name:"no work, the workspace and an open question are plans with no tasks" ~count:1 Gen.unit (fun () ->
          match
            ( Plan.read "```json\n{\"target\": \"project\", \"no_work\": \"a request to stop\"}\n```",
              Plan.read "```json\n{\"target\": \"workspace\", \"surface\": \"widget\", \"tasks\": [{\"title\": \"2048\", \"brief\": \"a 2048 game\"}]}\n```",
              Plan.read "```json\n{\"target\": \"ambiguous\", \"question\": \"For your TeaIDE or the project?\"}\n```" )
          with
          | Ok (No_work "a request to stop"), Ok (Workspace { surface = Widget; task }), Ok (Ambiguous _) -> task.title = "2048"
          | _ -> false);
      Test.make ~name:"workspace navigation preserves the destination and produces no coding tasks" ~count:(Pbt.count 50)
        Gen.(pair (oneof_list [ "sqlgg"; "TeaIDE"; "/work/другой проект" ]) (oneof_list [ ("project", Plan.Open_project); ("worktree", Plan.Open_worktree) ]))
        (fun (project, (name, destination)) ->
          let answer = Yojson.Safe.to_string (`Assoc [ ("target", `String "navigation"); ("project", `String project); ("destination", `String name) ]) in
          match Plan.read ("```json\n" ^ answer ^ "\n```") with
          | Ok (Navigate request as plan) -> request.project = project && request.destination = destination && Plan.tasks plan = []
          | _ -> false);
      Test.make ~name:"clarification keeps the supplied choices in order and falls back to a written answer" ~count:(Pbt.count 50)
        Gen.(list_size (int_range 0 5) (oneof_list [ ""; " Открыть существующий "; "Создать новый"; "Choose a different folder"; "Cancel" ]))
        (fun labels ->
          let question = "Куда перейти?" in
          let response =
            Yojson.Safe.to_string
              (`Assoc [ ("target", `String "ambiguous"); ("question", `String question); ("options", `List (List.map (fun label -> `String label) labels)) ])
          in
          let distinct =
            List.fold_left
              (fun kept label ->
                let label = String.trim label in
                if label = "" || List.mem label kept then kept else kept @ [ label ])
              [] labels
          in
          let expected = match List.length distinct with 2 | 3 -> distinct | _ -> [] in
          match Plan.read response with Ok (Ambiguous clarification) -> clarification.question = question && clarification.options = expected | _ -> false);
      Test.make ~name:"a brief that points at another task gets the other briefs" ~count:1 Gen.unit (fun () ->
          match
            Plan.read
              "```json\n{\"target\": \"project\", \"split\": \"independent\", \"tasks\": [{\"title\": \"CLI\", \"brief\": \"Print {\\\"tables\\\": []} from sqlgg-dbinfo.\"}, {\"title\": \"Widget\", \"brief\": \"Read the JSON contract above and draw it.\"}]}\n```"
          with
          | Ok (Split { first; second; _ }) ->
              (not (String.length first.brief > 60))
              && String.ends_with ~suffix:"Print {\"tables\": []} from sqlgg-dbinfo." second.brief
              && (let n = String.length "### CLI" in
                  let rec at i = i + n <= String.length second.brief && (String.sub second.brief i n = "### CLI" || at (i + 1)) in
                  at 0)
          | _ -> false);
    ]
