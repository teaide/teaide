type t = Open_store | Search of { words : string; kind : Apps.App.Kind.t option } | Show of string | Install of string | Update_all

let lowered text =
  let buffer = Buffer.create (String.length text) in
  let rec go at =
    match at < String.length text with
    | false -> ()
    | true -> (
        match (Char.code text.[at], if at + 1 < String.length text then Char.code text.[at + 1] else 0) with
        | 0xD0, second when second >= 0x90 && second <= 0x9F ->
            Buffer.add_char buffer '\xD0';
            Buffer.add_char buffer (Char.chr (second + 0x20));
            go (at + 2)
        | 0xD0, second when second >= 0xA0 && second <= 0xAF ->
            Buffer.add_char buffer '\xD1';
            Buffer.add_char buffer (Char.chr (second - 0x20));
            go (at + 2)
        | 0xD0, 0x81 ->
            Buffer.add_string buffer "\xD1\x91";
            go (at + 2)
        | code, _ ->
            Buffer.add_char buffer (Char.lowercase_ascii (Char.chr code));
            go (at + 1))
  in
  go 0;
  Buffer.contents buffer

let stores = [ "store"; "stores"; "ide-store"; "стор"; "сторе"; "стора"; "магазин"; "магазине"; "магазина" ]
let opening = [ "open"; "show"; "go"; "browse"; "открой"; "покажи"; "зайди"; "перейди" ]
let finding = [ "find"; "search"; "look"; "найди"; "поищи"; "ищи"; "найти" ]
let installing = [ "install"; "установи"; "поставь"; "установить"; "поставить" ]
let updating = [ "update"; "upgrade"; "обнови"; "обновить" ]
let apps = [ "apps"; "applications"; "app"; "приложения"; "приложение"; "аппы" ]

let filler =
  [ "the"; "a"; "an"; "my"; "all"; "please"; "me"; "for"; "in"; "on"; "from"; "to"; "it"; "its"; "of"; "ide"; "app"; "game"; "игру"; "приложение";
    "пожалуйста"; "мне"; "мои"; "все"; "в"; "во"; "из"; "на"; "для"; "с"; "teaide"; "for"; "page"; "страницу" ]

let kinds =
  [
    ([ "game"; "games"; "игру"; "игры"; "игра"; "игр" ], Apps.App.Kind.Game);
    ([ "canvas"; "canvases"; "shader"; "shaders"; "холст"; "шейдер" ], Canvas);
    ([ "server"; "servers"; "сервер"; "серверы" ], Server);
    ([ "filesystem"; "filesystems"; "folder"; "folders"; "файловую"; "папку" ], Filesystem);
    ([ "view"; "views"; "panel"; "panels"; "панель"; "виджет"; "виджеты" ], View);
    ([ "agent"; "agents"; "агента"; "агентов" ], Agent);
    ([ "layer"; "layers"; "слой"; "слои" ], Layer);
  ]

let read ~listed text =
  let words =
    List.filter (fun word -> word <> "")
      (List.map
         (fun word ->
           let edge = function '"' | '\'' | '.' | ',' | '!' | '?' | ':' | ';' | '`' | '(' | ')' -> true | _ -> false in
           let rec from i = if i < String.length word && edge word.[i] then from (i + 1) else i in
           let rec upto j = if j > 0 && edge word.[j - 1] then upto (j - 1) else j in
           let first = from 0 in
           String.sub word first (max 0 (upto (String.length word) - first)))
         (String.split_on_char ' ' (String.map (function '\n' | '\t' | '\r' -> ' ' | other -> other) (lowered text))))
  in
  let words = match words with "ide" :: "store" :: rest -> "ide-store" :: rest | words -> words in
  let named = List.exists (fun word -> List.mem word stores) words in
  let rest = List.filter (fun word -> not (List.mem word stores || List.mem word filler)) in
  let kind = List.find_map (fun word -> List.find_map (fun (said, kind) -> match List.mem word said with true -> Some kind | false -> None) kinds) words in
  let listed_in words = List.find_opt (fun name -> List.mem name words || List.mem (String.concat "-" words) [ name ]) listed in
  match (words, named) with
  | [], _ -> None
  | verb :: more, _ when List.mem verb updating && List.length more <= 3 && List.exists (fun word -> List.mem word apps) more -> Some Update_all
  | verb :: more, _ when List.mem verb installing -> (
      let name = String.concat "-" (rest more) in
      match (Apps.App.Name.of_string name, named, List.mem name listed, List.length (rest more) <= 3) with
      | Some _, true, _, true | Some _, _, true, true -> Some (Install name)
      | _ -> None)
  | verb :: more, true when List.mem verb finding ->
      let kind_words = List.concat_map fst kinds in
      Some (Search { words = String.concat " " (List.filter (fun word -> not (List.mem word kind_words)) (rest more)); kind })
  | verb :: more, true when List.mem verb opening -> (
      match listed_in (rest more) with Some name -> Some (Show name) | None -> Some Open_store)
  | words, true when rest words = [] -> Some Open_store
  | _ :: _, true | _ :: _, false -> None

let view = function
  | Open_store -> Protocol.Store_browse { search = ""; kind = None }
  | Search { words; kind } -> Store_browse { search = words; kind = Option.map Apps.App.Kind.to_string kind }
  | Show name | Install name -> Store_app_page { app = name }
  | Update_all -> Store_installed_apps
