type entry = { view : string; names : string list; dock : Protocol.dock_side }
type summoned = { said : string; ops : Protocol.arrangement_op list }

let catalogue ~widgets =
  let spaced name =
    let buffer = Buffer.create (String.length name + 4) in
    String.iteri
      (fun at c ->
        (match (at, c) with 0, _ -> () | _, 'A' .. 'Z' -> Buffer.add_char buffer ' ' | _ -> ());
        Buffer.add_char buffer (Char.lowercase_ascii c))
      name;
    Buffer.contents buffer
  in
  [
    { view = "explorer"; names = [ "explorer"; "files"; "file tree"; "проводник"; "файлы" ]; dock = Code_dock };
    { view = "search"; names = [ "search"; "find in files"; "поиск" ]; dock = Code_dock };
    { view = "scm"; names = [ "source control"; "scm"; "git"; "changes"; "контроль версий"; "гит" ]; dock = Code_dock };
    { view = "branches"; names = [ "branches"; "branch"; "git branches"; "ветки"; "бранчи" ]; dock = Code_dock };
    { view = "outline"; names = [ "outline"; "symbols"; "структура" ]; dock = Code_dock };
    { view = "debug"; names = [ "debugger"; "debug"; "run and debug"; "отладка"; "отладчик" ]; dock = Code_dock };
    { view = "tests"; names = [ "tests"; "test explorer"; "тесты" ]; dock = Code_dock };
    { view = "widgets"; names = [ "widgets"; "widget list"; "виджеты" ]; dock = Code_dock };
    { view = "integrations"; names = [ "integrations"; "интеграции" ]; dock = Code_dock };
    { view = "settings"; names = [ "settings"; "настройки" ]; dock = Code_dock };
    { view = "problems"; names = [ "problems"; "errors"; "diagnostics"; "проблемы"; "ошибки" ]; dock = Bottom_dock };
    { view = "terminal"; names = [ "terminal"; "shell"; "терминал"; "консоль" ]; dock = Bottom_dock };
    { view = "terminals"; names = [ "terminals"; "processes"; "терминалы"; "процессы" ]; dock = Bottom_dock };
    { view = "test-runs"; names = [ "test runs"; "test results"; "latest tests"; "результаты тестов" ]; dock = Bottom_dock };
    { view = "output"; names = [ "output"; "вывод" ]; dock = Bottom_dock };
    { view = "timeline"; names = [ "timeline"; "history"; "история" ]; dock = Bottom_dock };
    { view = "threads"; names = [ "threads"; "ask threads"; "треды" ]; dock = Bottom_dock };
    { view = "evidence"; names = [ "evidence"; "agent evidence" ]; dock = Right_dock };
    { view = "room"; names = [ "review room"; "room"; "комната ревью"; "комнату ревью"; "комната"; "комнату" ]; dock = Right_dock };
    { view = "agent"; names = [ "stage"; "agents conversation"; "сцена"; "сцену" ]; dock = Right_dock };
  ]
  @ List.map
      (fun name ->
        { view = "widget:" ^ name; names = List.sort_uniq compare [ Sessions.Words.lowered name; spaced name ]; dock = Right_dock })
      widgets

let read entries ~last text =
  let words =
    List.filter
      (fun word -> word <> "")
      (String.split_on_char ' '
         (String.map (function ',' | '.' | '!' | '?' | ';' | ':' | '"' | '\'' | '\n' | '\t' -> ' ' | c -> c) (Sessions.Words.lowered (String.trim text))))
  in
  let gestures =
    List.map (fun verb -> (verb, `Summon)) [ "show"; "open"; "activate"; "display"; "bring"; "покажи"; "открой"; "включи"; "активируй"; "выведи" ]
    @ List.map (fun verb -> (verb, `Dismiss)) [ "hide"; "close"; "dismiss"; "спрячь"; "скрой"; "закрой"; "убери" ]
    @ List.map (fun verb -> (verb, `Move)) [ "put"; "move"; "place"; "dock"; "перенеси"; "перемести"; "поставь"; "положи" ]
  and fillers = [ "the"; "my"; "a"; "up"; "panel"; "pane"; "view"; "widget"; "please"; "on"; "at"; "to"; "in"; "панель"; "виджет"; "пожалуйста"; "мне"; "на" ]
  and sides =
    [
      ("left", Protocol.Code_dock); ("right", Right_dock); ("bottom", Bottom_dock); ("below", Bottom_dock); ("down", Bottom_dock); ("beside", Right_dock); ("слева", Code_dock);
      ("влево", Code_dock); ("справа", Right_dock); ("вправо", Right_dock); ("снизу", Bottom_dock); ("вниз", Bottom_dock);
    ]
  and pronouns = [ "it"; "this"; "его"; "её"; "ее"; "это"; "эту" ] in
  let side = List.find_map (fun word -> List.assoc_opt word sides) words in
  let rest = List.filter (fun word -> not (List.mem word fillers || List.mem_assoc word sides)) words in
  let named phrase =
    let bare name = String.concat " " (List.filter (fun word -> word <> "" && not (List.mem word fillers)) (String.split_on_char ' ' name)) in
    let begun =
      match List.filter (fun entry -> List.exists (fun name -> String.starts_with ~prefix:(phrase ^ " ") (bare name)) entry.names) entries with
      | [ only ] -> Some only
      | [] | _ :: _ :: _ -> None
    in
    Option.fold
      ~none:(Option.fold ~none:begun ~some:Option.some (List.find_opt (fun entry -> List.exists (fun name -> bare name = phrase) entry.names) entries))
      ~some:(fun _ -> Option.bind last (fun view -> List.find_opt (fun entry -> entry.view = view) entries))
      (List.find_opt (String.equal phrase) pronouns)
  in
  let title entry = match entry.names with first :: _ -> String.capitalize_ascii first | [] -> entry.view in
  let where : Protocol.dock_side -> string = function
    | Code_dock | Left_dock -> "on the left"
    | Right_dock -> "on the right"
    | Bottom_dock -> "below"
  in
  match rest with
  | verb :: target :: more -> (
      match (List.assoc_opt verb gestures, named (String.concat " " (target :: more))) with
      | Some `Summon, Some entry ->
          let dock = Option.value ~default:entry.dock side in
          Some { said = title entry ^ " is " ^ where dock ^ "."; ops = [ Place_view { view = entry.view; dock; layout = None } ] }
      | Some `Dismiss, Some entry -> Some { said = title entry ^ " is hidden."; ops = [ Hide_dock { dock = entry.dock; layout = None } ] }
      | Some `Move, Some entry ->
          Option.map (fun dock -> { said = title entry ^ " is " ^ where dock ^ " now."; ops = [ Place_view { view = entry.view; dock; layout = None } ] }) side
      | None, _ | _, None -> None)
  | [ _ ] | [] -> None
