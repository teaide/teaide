type reach = Speaker | Everyone
type summoned = { said : string; ops : Protocol.arrangement_op list; reach : reach }
type machine = Unnamed | Named of string
type toolchain = Which_toolchain | Use_switch of string

type reading =
  | Summoned of summoned
  | Asked of { question : string; choices : (string * summoned) list }
  | Connecting of { machine : machine; path : string option; access : Protocol.machine_access }
  | Defining of string
  | Toolchain of toolchain

type resolved = Found of Catalogue.entry | Between of Catalogue.entry * Catalogue.entry * Catalogue.entry list | Unknown
type matching = Names_only | Names_and_descriptions

let kind_words : (string list * Ref.kind list) list =
  [
    ([ "view"; "views"; "вид" ], [ View; Widget ]);
    ([ "widget"; "widgets"; "виджет"; "виджета"; "виджеты"; "виджетов"; "chart"; "charts"; "график"; "графики"; "графиком" ], [ Widget; View ]);
    ([ "layout"; "layouts"; "раскладка"; "раскладку"; "раскладки"; "макет" ], [ Layout ]);
    ([ "layer"; "layers"; "слой"; "слоя"; "слои" ], [ Layer ]);
    ([ "pack"; "packs"; "пакет" ], [ Pack ]);
    ([ "session"; "sessions"; "chat"; "chats"; "goal"; "goals"; "conversation"; "сессия"; "сессию"; "сессии"; "чат"; "цель"; "цели" ], [ Session ]);
    ([ "agent"; "agents"; "агент"; "агента"; "агенты"; "агентов" ], [ Agent ]);
    ([ "person"; "people"; "человек"; "коллега"; "коллегу" ], [ Person ]);
    ([ "file"; "files"; "файл"; "файла"; "файлы" ], [ File ]);
    ([ "diff"; "diffs"; "change"; "changes"; "дифф"; "изменение"; "изменения" ], [ Diff ]);
    ([ "comment"; "comments"; "комментарий"; "комментария"; "коммент" ], [ Comment ]);
    ([ "thread"; "threads"; "тред"; "треду"; "треда"; "треды"; "тредом" ], [ Thread; Comment ]);
    ([ "integration"; "integrations"; "интеграция"; "интеграцию"; "интеграции" ], [ Integration ]);
    ([ "setting"; "settings"; "настройка"; "настройку"; "настройки" ], [ Setting ]);
    ([ "command"; "commands"; "команда"; "команду"; "команды" ], [ Command ]);
    ([ "evidence"; "card"; "cards"; "карточка"; "карточку"; "доказательства" ], [ Evidence ]);
    ([ "machine"; "machines"; "host"; "hosts"; "server"; "машина"; "машину"; "машине"; "машины"; "сервер"; "компьютер" ], [ Machine ]);
    ([ "terminal"; "terminals"; "терминал"; "терминала"; "терминалы"; "терминале"; "терминалом" ], [ Terminal ]);
    ([ "budget"; "budgets"; "spend"; "бюджет"; "бюджета"; "бюджеты"; "расход" ], [ Budget ]);
    ([ "store"; "стор"; "сторе"; "магазин"; "магазине" ], [ Store_app ]);
  ]

let kind_named word = List.find_map (fun (said, kinds) -> match List.mem word said with true -> Some kinds | false -> None) kind_words

let kind_of word =
  Option.fold
    ~none:
      (List.find_map
         (fun (said, kinds) ->
           match Names.bound word > 1 && List.exists (fun known -> Names.bound known > 1 && Names.distance word known = 1) said with true -> Some kinds | false -> None)
         kind_words)
    ~some:Option.some (kind_named word)

let kinds_named phrase = List.sort_uniq compare (List.concat_map (fun word -> Option.value ~default:[] (kind_of word)) (Names.words (Names.key phrase)))

let resolve ?(matching = Names_and_descriptions) map ~within action phrase =
  let able = List.filter (fun (entry : Catalogue.entry) -> List.mem action entry.can.acts) (Catalogue.entries map) in
  let usable ref = Option.bind (Catalogue.find map ref) (fun (entry : Catalogue.entry) -> match List.mem action entry.can.acts with true -> Some entry | false -> None) in
  let counted ?(most = max_int) found =
    let unique =
      List.fold_left
        (fun kept (entry : Catalogue.entry) -> match List.exists (fun (known : Catalogue.entry) -> known.ref = entry.ref) kept with true -> kept | false -> kept @ [ entry ])
        [] found
    in
    match unique with
    | [] -> None
    | [ only ] -> Some (Found only)
    | first :: second :: rest when List.length unique <= most -> Some (Between (first, second, rest))
    | _ :: _ :: _ -> Some Unknown
  in
  let key = Names.key phrase in
  let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' key) in
  let named key entries = List.filter (fun (entry : Catalogue.entry) -> List.exists (fun name -> Names.key name = key) entry.names) entries in
  let described words entries =
    List.filter
      (fun (entry : Catalogue.entry) ->
        let known = List.concat_map Names.words (entry.about :: entry.names) in
        words <> [] && List.for_all (fun word -> List.exists (Names.fits word) known) words)
      entries
  in
  let misspelt key entries =
    let near =
      List.filter_map
        (fun (entry : Catalogue.entry) ->
          Option.map (fun least -> (least, entry))
            (List.fold_left
               (fun best name ->
                 let apart = Names.distance key (Names.key name) in
                 match apart <= Names.bound key with true -> Some (Option.fold ~none:apart ~some:(min apart) best) | false -> best)
               None entry.names))
        entries
    in
    let least = List.fold_left (fun least (apart, _) -> min least apart) max_int near in
    List.filter_map (fun (apart, entry) -> match apart = least with true -> Some entry | false -> None) near
  in
  let begun key entries =
    List.filter
      (fun (entry : Catalogue.entry) ->
        List.exists
          (fun name ->
            let name = Names.key name in
            String.starts_with ~prefix:(key ^ " ") name || (Names.bound key > 0 && String.starts_with ~prefix:key name))
          entry.names)
      entries
  in
  let pointed () =
    match List.mem key (Catalogue.pointing map) with
    | false -> None
    | true ->
        Some
          (Option.fold ~none:Unknown
             ~some:(fun entry -> Found entry)
             (List.find_map
                (fun ref -> Option.bind ref usable)
                ((Catalogue.focus map :: List.map Option.some (Catalogue.named map ~within))
                @ List.map
                    (fun (presence : Catalogue.presence) ->
                      Option.fold ~none:(Option.bind presence.item (fun item -> Result.to_option (Ref.of_uri item))) ~some:(Ref.make File) presence.file)
                    (Catalogue.present map))))
  in
  let someones () =
    Option.map
      (fun person ->
        Option.fold ~none:Unknown
          ~some:(fun entry -> Found entry)
          (List.find_map
             (fun (presence : Catalogue.presence) ->
               match List.exists (fun word -> List.exists (Names.fits word) (Names.words presence.name)) person with
               | false -> None
               | true ->
                   Option.bind
                     (Option.fold ~none:(Option.bind presence.item (fun item -> Result.to_option (Ref.of_uri item))) ~some:(Ref.make File) presence.file)
                     usable)
             (Catalogue.present map)))
      (match (words, List.rev words) with
      | ("what" | "one") :: _, "open" :: "has" :: before -> (
          match List.rev before with _ :: (_ :: _ as person) -> Some person | [ _ ] | [] -> None)
      | "что" :: "открыто" :: "у" :: (_ :: _ as person), _ -> Some person
      | _ -> None)
  in
  let kinded () =
    List.find_map
      (fun ((kinds : Ref.kind list), rest) ->
        let among = List.filter (fun (entry : Catalogue.entry) -> List.mem entry.ref.kind kinds) able in
        let rest_key = String.concat " " rest in
        List.find_map
          (fun step -> step ())
          [
            (fun () -> counted (named rest_key among));
            (fun () -> counted ~most:4 (described rest among));
            (fun () -> counted ~most:4 (misspelt rest_key among @ begun rest_key among));
          ])
      (match (words, List.rev words) with
      | first :: (_ :: _ as rest), last :: before ->
          Option.to_list (Option.map (fun kinds -> (kinds, rest)) (kind_of first)) @ Option.to_list (Option.map (fun kinds -> (kinds, List.rev before)) (kind_of last))
      | _ -> [])
  in
  Option.fold
    ~none:
      (match key with
      | "" -> Unknown
      | _ ->
          Option.value ~default:Unknown
            (List.find_map
               (fun step -> step ())
               [
                 pointed;
                 someones;
                 (fun () -> counted (named key able));
                 (fun () -> match words with [ word ] -> Option.map (fun _ -> Unknown) (kind_named word) | _ -> None);
                 kinded;
                 (fun () -> counted ~most:4 (misspelt key able @ begun key able));
                 (fun () ->
                   match matching with
                   | Names_only -> None
                   | Names_and_descriptions ->
                       counted ~most:4
                         (described words (List.filter (fun (entry : Catalogue.entry) -> match entry.where.place with Conversation _ -> false | _ -> true) able)));
               ]))
    ~some:(fun ref -> Option.fold ~none:Unknown ~some:(fun entry -> Found entry) (usable ref))
    (List.find_map (fun token -> Result.to_option (Ref.of_uri token)) (String.split_on_char ' ' (String.trim phrase)))

let shared words =
  let sharing = [ "everyone"; "everybody"; "всем"; "всех" ] in
  match List.rev words with
  | last :: [ verb ] when List.mem last sharing -> (Everyone, [ verb; "it" ])
  | last :: before when List.mem last sharing -> (Everyone, List.rev before)
  | _ -> (Speaker, words)

let said_words text = List.filter (fun word -> word <> "") (String.split_on_char ' ' (Names.key text))
let opening = [ "open"; "открой"; "откройте" ]

let opening_project text =
  let kind = function
    | word when List.mem word opening -> `Verb
    | "project" | "проект" -> `Project
    | word when Names.distance word "проект" = 1 -> `Project
    | word -> `Name word
  in
  match List.map kind (said_words text) with
  | ( [ `Verb; `Project; `Name name ]
    | [ `Verb; `Name name; `Project ]
    | [ `Project; `Verb; `Name name ]
    | [ `Name name; `Verb; `Project ]
    | [ `Project; `Name name; `Verb ]
    | [ `Name name; `Project; `Verb ] )
    when not (String.contains name '/') ->
      Some name
  | _ -> None

let reach text = fst (shared (said_words text))
let audience reach by = Option.map (fun by -> match reach with Speaker -> Protocol.To_speaker { by } | Everyone -> To_everyone { by }) by

let acting reach (entry : Catalogue.entry) action side =
  let where : Protocol.dock_side -> string = function Code_dock | Left_dock -> "on the left" | Right_dock -> "on the right" | Bottom_dock -> "below" in
  let uri = Ref.to_uri entry.ref in
  let opened = match entry.ref.kind with View | Widget -> [] | _ -> [ Protocol.Open_object { ref = uri } ] in
  let told said = match entry.ref.kind with Budget -> entry.title ^ ": " ^ entry.about ^ "." | _ -> said in
  match (action, entry.where.place) with
  | (Catalogue.Show | Focus), Catalogue.Panel { view; dock } ->
      let dock = Option.value ~default:dock side in
      Some { reach; said = told (entry.title ^ " is " ^ where dock ^ "."); ops = Protocol.Place_view { view; dock; layout = None } :: opened }
  | Hide, Panel { dock; _ } -> Some { reach; said = entry.title ^ " is hidden."; ops = [ Hide_dock { dock; layout = None } ] }
  | Move, Panel { view; _ } ->
      Option.map (fun dock -> { reach; said = entry.title ^ " is " ^ where dock ^ " now."; ops = Protocol.Place_view { view; dock; layout = None } :: opened }) side
  | (Show | Focus | Chat), Conversation { goal = Goal_id goal } ->
      Some
        {
          reach;
          said = told ("The chat of " ^ entry.title ^ " is open.");
          ops =
            List.map
              (fun ref -> Protocol.Open_object { ref = Ref.to_uri ref })
              (Option.to_list (Ref.make Session goal) @ match entry.ref.kind with Agent | Budget -> [ entry.ref ] | _ -> []);
        }
  | (Show | Focus), Document -> Some { reach; said = entry.title ^ " is open."; ops = opened }
  | (Show | Focus | Follow), Presence -> Some { reach; said = "Following " ^ entry.title ^ "."; ops = opened }
  | (Show | Switch), Arrangement ->
      Some
        {
          reach;
          said = entry.title ^ " is shown.";
          ops = [ (match entry.ref.kind with Pack -> Protocol.Switch_workspace { pack = entry.ref.id } | _ -> Switch_layout { layout = entry.ref.id }) ];
        }
  | Show, Runnable -> Some { reach; said = "Ran " ^ entry.title ^ "."; ops = opened }
  | (Show | Focus), Inside container -> Some { reach; said = entry.title ^ " is open."; ops = Protocol.Open_object { ref = Ref.to_uri container } :: opened }
  | Hide, (Conversation _ | Document | Presence | Arrangement | Runnable | Inside _)
  | Move, (Conversation _ | Document | Presence | Arrangement | Runnable | Inside _)
  | Chat, (Panel _ | Document | Presence | Arrangement | Runnable | Inside _)
  | Follow, (Panel _ | Conversation _ | Document | Arrangement | Runnable | Inside _)
  | Switch, (Panel _ | Conversation _ | Document | Presence | Runnable | Inside _)
  | Focus, (Arrangement | Runnable) ->
      None

let noun : Ref.kind -> string = function
  | Pack -> "workspace"
  | Session -> "session"
  | Diff -> "change"
  | Store_app -> "app in the store"
  | ( View | Widget | Layout | Layer | Agent | Person | File | Comment | Integration | Setting | Command | Evidence | Machine | Terminal | Thread
    | Budget ) as kind ->
      Ref.word kind

let read map ~within text =
  let reach, words = shared (said_words text) in
  let gestures : (string * Catalogue.action) list =
    List.map (fun verb -> (verb, Catalogue.Show)) [ "show"; "open"; "activate"; "display"; "bring"; "go"; "return"; "reopen"; "resume"; "покажи"; "открой"; "включи"; "активируй"; "выведи"; "вернись"; "вернемся"; "вернёмся"; "вернуться" ]
    @ List.map (fun verb -> (verb, Catalogue.Hide)) [ "hide"; "close"; "dismiss"; "спрячь"; "скрой"; "закрой"; "убери" ]
    @ List.map (fun verb -> (verb, Catalogue.Move)) [ "put"; "move"; "place"; "dock"; "перенеси"; "перемести"; "поставь"; "положи" ]
    @ List.map (fun verb -> (verb, Catalogue.Focus)) [ "focus"; "сфокусируй" ]
    @ List.map (fun verb -> (verb, Catalogue.Follow)) [ "follow"; "следуй"; "следи" ]
    @ List.map (fun verb -> (verb, Catalogue.Switch)) [ "switch"; "переключись"; "переключи" ]
  and sides : (string * Protocol.dock_side) list =
    [
      ("left", Code_dock); ("right", Right_dock); ("bottom", Bottom_dock); ("below", Bottom_dock); ("down", Bottom_dock); ("beside", Right_dock); ("слева", Code_dock);
      ("влево", Code_dock); ("налево", Code_dock); ("справа", Right_dock); ("вправо", Right_dock); ("направо", Right_dock); ("снизу", Bottom_dock); ("вниз", Bottom_dock);
    ]
  in
  let machine phrase = match resolve map ~within Show ("machine " ^ phrase) with Found ({ ref = { kind = Machine; _ }; _ } as entry) -> Some entry | Found _ | Between _ | Unknown -> None in
  let connecting () =
    let verbs = [ "connect"; "подключи"; "подключись"; "подключиться"; "подключите"; "подключимся" ] in
    let path = List.find_opt (fun token -> String.starts_with ~prefix:"~" token || String.starts_with ~prefix:"/" token) (String.split_on_char ' ' (String.trim text)) in
    let how =
      match (List.exists (fun word -> List.mem word verbs) words, List.mem "ssh" words, path, List.exists (fun word -> List.mem word opening) words) with
      | true, true, _, _ -> Some `Over_ssh
      | true, false, _, _ -> Some `Connect
      | false, _, Some _, true -> Some `Folder
      | false, _, (Some _ | None), _ -> None
    in
    Option.bind how (fun how ->
        let writes = [ "write"; "writes"; "writing"; "edit"; "запись"; "записью"; "писать"; "редактировать" ] in
        let dropped =
          verbs @ opening @ writes
          @ [ "меня"; "к"; "ко"; "по"; "ssh"; "over"; "via"; "using"; "and"; "read"; "access"; "и"; "чтение"; "доступ"; "доступом" ]
          @ [ "machine"; "машине"; "машину"; "машина"; "host"; "хосту"; "server"; "серверу" ]
        in
        let rest = List.filter (fun word -> not (List.mem word dropped) && not (String.starts_with ~prefix:"~" word || String.starts_with ~prefix:"/" word)) words in
        let called =
          match rest with
          | _ :: _ -> None
          | [] ->
              let aliases = List.filter_map (fun (entry : Catalogue.entry) -> match entry.ref with { kind = Machine; id } -> Some id | _ -> None) (Catalogue.entries map) in
              List.find_map (fun word -> List.find_opt (fun alias -> Names.key alias = Names.key word) aliases) (List.filter (fun word -> not (List.mem word verbs)) words)
        in
        let asked = Option.fold ~none:words ~some:(fun alias -> List.filteri (fun at _ -> Some at <> List.find_index (fun word -> Names.key word = Names.key alias) words) words) called in
        let access = match List.exists (fun word -> List.mem word writes) asked with true -> Protocol.Machine_writes | false -> Machine_reads in
        let named =
          match (rest, how) with
          | [], (`Over_ssh | `Connect) -> Some (Option.fold ~none:Unnamed ~some:(fun alias -> Named alias) called)
          | [], `Folder -> Option.map (fun alias -> Named alias) called
          | _ :: _, _ -> (
              match (machine (String.concat " " rest), rest, how) with
              | Some { ref = { id = "local"; _ }; _ }, _, _ -> None
              | Some entry, _, _ -> Some (Named entry.ref.id)
              | None, [ token ], (`Over_ssh | `Connect) when String.exists (fun c -> c = '@' || c = '.' || c = ':') token -> Some (Named token)
              | None, [ token ], `Over_ssh -> Some (Named token)
              | None, _, `Over_ssh -> Some Unnamed
              | None, _, (`Connect | `Folder) -> None)
        in
        Option.map (fun machine -> Connecting { machine; path; access }) named)
  in
  let looked () =
    Option.bind
      (match words with "что" :: "открыто" :: (_ :: _ as rest) | "what" :: "is" :: "open" :: (_ :: _ as rest) | "what" :: "open" :: (_ :: _ as rest) -> Some rest | _ -> None)
      (fun rest ->
        Option.bind (machine (String.concat " " rest)) (fun entry -> Option.map (fun summoned -> Summoned summoned) (acting reach entry Show None)))
  in
  let defining () =
    let defined = [ "defined"; "declared"; "определён"; "определен"; "определена"; "определено"; "определяется"; "объявлен"; "объявлена" ] in
    let asked =
      match Names.words text with
      | "where" :: "is" :: name :: last :: _ when List.mem last defined -> Some name
      | "where" :: name :: last :: _ when List.mem last defined -> Some name
      | ("find" | "show" | "open") :: ("the" | "a") :: "definition" :: "of" :: name :: _
      | ("find" | "show" | "open") :: "definition" :: "of" :: name :: _
      | "go" :: "to" :: "definition" :: "of" :: name :: _
      | "go" :: "to" :: "the" :: "definition" :: "of" :: name :: _
      | ("найди" | "покажи" | "открой") :: "определение" :: name :: _ ->
          Some name
      | "где" :: last :: name :: _ when List.mem last defined -> Some name
      | "где" :: name :: last :: _ when List.mem last defined -> Some name
      | _ -> None
    in
    let named token =
      match String.length token > 0 && not (String.contains "0123456789." token.[0]) with
      | true -> String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' | '\'' | '$' -> true | _ -> false) token
      | false -> false
    in
    Option.bind asked (fun lowered ->
        Option.map
          (fun name -> Defining name)
          (List.find_opt
             (fun token -> named token && String.lowercase_ascii token = lowered)
             (List.map
                (fun token ->
                  let rec trimmed token =
                    let n = String.length token in
                    match n > 0 && String.contains "`'\"?!,;:.()" token.[n - 1] with
                    | true -> trimmed (String.sub token 0 (n - 1))
                    | false -> ( match n > 0 && String.contains "`'\"(" token.[0] with true -> trimmed (String.sub token 1 (n - 1)) | false -> token)
                  in
                  trimmed token)
                (String.split_on_char ' ' (String.trim text)))))
  in
  let toolchain () =
    let raw = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.trim text)) in
    let lowered = List.map String.lowercase_ascii raw in
    let rec named = function
      | (("switch" | "свитч"), _) :: (_, name) :: _ -> Some (String.trim (String.map (function '"' | '\'' | '?' | '!' | ',' | ';' -> ' ' | c -> c) name))
      | _ :: rest -> named rest
      | [] -> None
    in
    let said words = List.find_opt (fun word -> List.mem word words) lowered in
    match
      ( said [ "use"; "используй"; "использовать"; "возьми" ],
        Option.bind (named (List.combine lowered raw)) (function "" -> None | name -> Some name),
        said [ "toolchain"; "toolchain?"; "тулчейн"; "тулчейн?" ] )
    with
    | Some _, Some name, _ -> Some (Toolchain (Use_switch name))
    | _, _, Some _ -> Some (Toolchain Which_toolchain)
    | _, _, None -> None
  in
  let listed () =
    match words with
    | [ "what"; "open" ] | [ "what"; "is"; "open" ] | [ "what"; "do"; "i"; "have"; "open" ] | [ "what"; "have"; "i"; "got"; "open" ] | [ "что"; "открыто" ] | [ "что"; "у"; "меня"; "открыто" ] ->
        let shown =
          List.filter_map
            (fun (entry : Catalogue.entry) ->
              match (entry.ref.kind, entry.where.state) with
              | Layer, _ | _, Closed -> None
              | _, Open where -> Some (entry.title ^ " (" ^ noun entry.ref.kind ^ ", " ^ where ^ ")"))
            (Catalogue.entries map)
        in
        Some
          (Summoned
             {
               reach;
               ops = [];
               said =
                 (match shown with
                 | [] -> "Nothing is open that I can see."
                 | _ :: _ ->
                     "Open now: "
                     ^ String.concat "; " (List.filteri (fun at _ -> at < 12) shown)
                     ^ (match List.length shown - 12 with more when more > 0 -> "; and " ^ string_of_int more ^ " more." | _ -> "."));
             })
    | _ -> None
  in
  match (Option.fold ~none:(toolchain ()) ~some:Option.some (defining ()), connecting (), looked (), listed (), words) with
  | Some reading, _, _, _, _ | None, Some reading, _, _, _ | None, None, Some reading, _, _ | None, None, None, Some reading, _ -> Some reading
  | None, None, None, None, ([] | [ _ ]) -> None
  | None, None, None, None, verb :: rest ->
      Option.bind (List.assoc_opt verb gestures) (fun action ->
          let side, target =
            match List.rev rest with last :: before when List.mem_assoc last sides -> (List.assoc_opt last sides, List.rev before) | _ -> (None, rest)
          in
          let phrase = Option.value ~default:(String.concat " " target) (List.find_opt (String.starts_with ~prefix:"teaide:") (String.split_on_char ' ' (String.trim text))) in
          let matching = match action with Catalogue.Show -> Names_only | _ -> Names_and_descriptions in
          match (phrase, resolve ~matching map ~within action phrase) with
          | "", _ | _, Unknown -> None
          | _, Found entry -> Option.map (fun summoned -> Summoned summoned) (acting reach entry action side)
          | _, Between (first, second, rest) -> (
              let labelled =
                List.filter_map (fun (entry : Catalogue.entry) -> Option.map (fun summoned -> (entry, summoned)) (acting reach entry action side)) (first :: second :: rest)
              in
              let label (entry : Catalogue.entry) =
                let plain = entry.title ^ " (" ^ noun entry.ref.kind ^ ")" in
                match List.length (List.filter (fun ((other : Catalogue.entry), _) -> other.title = entry.title && other.ref.kind = entry.ref.kind) labelled) with
                | 0 | 1 -> plain
                | _ -> entry.title ^ " (" ^ noun entry.ref.kind ^ " " ^ entry.ref.id ^ ")"
              in
              match labelled with
              | [] -> None
              | [ (_, summoned) ] -> Some (Summoned summoned)
              | _ :: _ :: _ -> Some (Asked { question = "Which one do you mean?"; choices = List.map (fun (entry, summoned) -> (label entry, summoned)) labelled })))
