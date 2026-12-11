type grant = Tests | Builds | Command of string
type setting = Cheaper_model | Use_model of string | Budget of int | Run_freely of grant | Ask_first of grant | Land_in of Protocol.workspace_place
type t = Setting of setting | Addressed of { name : string; rest : string } | Question of string | Follow of string
type scope = Standalone | Conversation

let lowered text =
  let buffer = Buffer.create (String.length text) in
  let n = String.length text in
  let rec walk i =
    match (i < n, i + 1 < n) with
    | false, _ -> ()
    | true, true when text.[i] = '\xD0' ->
        let next = Char.code text.[i + 1] in
        (match next with
        | _ when next >= 0x90 && next <= 0x9F -> Buffer.add_string buffer (Printf.sprintf "\xD0%c" (Char.chr (next + 0x20)))
        | _ when next >= 0xA0 && next <= 0xAF -> Buffer.add_string buffer (Printf.sprintf "\xD1%c" (Char.chr (next - 0x20)))
        | 0x81 -> Buffer.add_string buffer "\xD0\xB5"
        | _ -> Buffer.add_string buffer (String.sub text i 2));
        walk (i + 2)
    | true, true when text.[i] = '\xD1' && text.[i + 1] = '\x91' ->
        Buffer.add_string buffer "\xD0\xB5";
        walk (i + 2)
    | true, _ ->
        Buffer.add_char buffer (Char.lowercase_ascii text.[i]);
        walk (i + 1)
  in
  walk 0;
  Buffer.contents buffer

let tokens text =
  let text = String.trim (lowered text) in
  let digits, rest =
    let n = String.length text in
    let rec cut i = if i < n && (match text.[i] with '0' .. '9' | '.' | ' ' | ',' | '_' -> true | _ -> false) then cut (i + 1) else i in
    let at = cut 0 in
    (String.sub text 0 at, String.trim (String.sub text at (n - at)))
  in
  let whole = String.concat "" (String.split_on_char ' ' (String.concat "" (String.split_on_char '_' digits))) in
  let scale =
    match rest with
    | "" -> Some 1.
    | "k" | "к" | "тыс" | "тысяч" | "thousand" -> Some 1_000.
    | "m" | "м" | "млн" | "million" | "миллион" | "миллиона" | "миллионов" -> Some 1_000_000.
    | _ -> None
  in
  let number =
    match (String.contains whole '.', String.split_on_char ',' whole) with
    | true, _ -> float_of_string_opt whole
    | false, [ one ] -> float_of_string_opt one
    | false, first :: groups when List.for_all (fun group -> String.length group = 3) groups -> float_of_string_opt (String.concat "" (first :: groups))
    | false, [ whole; fraction ] -> float_of_string_opt (whole ^ "." ^ fraction)
    | false, _ -> None
  in
  Option.bind (Option.bind number (fun number -> Option.map (fun scale -> number *. scale) scale)) (fun amount ->
      match Float.is_integer (Float.round amount) && amount >= 1. && amount < 1e12 with
      | true -> Some (int_of_float (Float.round amount))
      | false -> None)

let spoken text =
  List.map
    (fun word ->
      if String.ends_with ~suffix:"." word && String.length word > 1 && not (String.contains (String.sub word 0 (String.length word - 1)) '.') then
        String.sub word 0 (String.length word - 1)
      else word)
    (List.filter (fun word -> word <> "")
       (String.split_on_char ' ' (String.map (function ',' | ';' | '!' | '?' | '"' | '(' | ')' | '\n' | '\t' -> ' ' | c -> c) (lowered text))))

let unordered text = List.sort String.compare (spoken text)

let read ?(scope = Standalone) text =
  let trimmed = String.trim text in
  let words = spoken trimmed in
  let spaced = " " ^ String.concat " " words ^ " " in
  let has piece =
    let n = String.length piece in
    let rec at i = i + n <= String.length spaced && (String.sub spaced i n = piece || at (i + 1)) in
    n > 0 && at 0
  in
  let starts stems = List.exists (fun word -> List.exists (fun stem -> String.starts_with ~prefix:stem word) stems) words in
  let amount =
    let rec scan = function
      | first :: second :: rest -> (
          match (tokens (first ^ " " ^ second), tokens first) with
          | Some found, _ when not (String.for_all (function '0' .. '9' | '.' | ',' -> true | _ -> false) second) -> Some found
          | _, Some found -> Some found
          | _, None -> scan (second :: rest))
      | [ last ] -> tokens last
      | [] -> None
    in
    scan words
  in
  let quoted =
    match String.split_on_char '`' trimmed with _ :: command :: _ when String.trim command <> "" -> Some (String.trim command) | _ -> None
  in
  let grant () =
    match (quoted, starts [ "test"; "тест" ], starts [ "build"; "сборк"; "собир"; "компил"; "compil" ]) with
    | Some command, _, _ -> Some (Command command)
    | None, true, _ -> Some Tests
    | None, false, true -> Some Builds
    | None, false, false -> None
  in
  let freely = List.exists has [ " without asking"; " without asking me"; " without a prompt"; " без спроса"; " без вопросов"; " не спрашивая"; " без подтвержден" ]
  and first = List.exists has [ " ask before"; " ask me before"; " ask first"; " спрашивай перед"; " спрашивай прежде"; " спроси перед"; " спрашивай, прежде" ] in
  let model_named = List.find_opt (fun word -> List.exists (fun family -> String.starts_with ~prefix:family word) [ "claude-"; "opus"; "sonnet"; "haiku"; "gpt-" ]) words in
  let modelled = starts [ "model"; "модел" ] in
  let cheaper = starts [ "cheaper"; "cheap"; "дешевл"; "подешевл"; "дешев" ] in
  let budgeted = starts [ "budget"; "бюджет"; "token"; "токен" ] in
  let team = List.exists has [ " for the team"; " for my team"; " для команды"; " for everyone"; " для всех" ]
  and own = List.exists has [ " just for me"; " only for me"; " только для меня"; " только мне" ] in
  let placing = starts [ "make"; "keep"; "put"; "move"; "share"; "сделай"; "положи"; "перенеси"; "оставь" ] in
  let plain =
    let words = match words with "а" :: (_ :: _ as remaining) -> remaining | _ -> words in
    let opens phrases = List.find_opt (fun phrase -> List.length phrase <= List.length words && List.filteri (fun index _ -> index < List.length phrase) words = phrase) phrases in
    let request =
      opens
        [
          [ "can"; "you" ]; [ "could"; "you" ]; [ "would"; "you" ]; [ "will"; "you" ]; [ "can"; "we" ]; [ "could"; "we" ]; [ "how"; "about" ]; [ "what"; "if" ];
          [ "why"; "not" ]; [ "is"; "it"; "possible" ]; [ "можешь" ]; [ "можете" ]; [ "можно" ]; [ "сможешь" ]; [ "не"; "мог" ]; [ "как"; "насчет" ]; [ "давай" ];
        ]
    in
    let asked =
      match words with
      | [] -> None
      | first :: rest ->
          Option.map
            (fun _ -> trimmed)
            (List.find_map Fun.id
               [
                 List.find_opt (( = ) first)
                   [
                     "what"; "what's"; "whats"; "which"; "who"; "whom"; "whose"; "where"; "when"; "why"; "how"; "что"; "какой"; "какая"; "какое"; "какие";
                     "каких"; "каким"; "какую"; "кто"; "где"; "когда"; "почему"; "зачем"; "как"; "сколько"; "чей"; "чья"; "чье"; "чьи"; "откуда"; "куда";
                     "разве"; "explain"; "объясни"; "расскажи";
                   ];
                 Option.bind
                   (List.find_opt (( = ) first) [ "is"; "are"; "was"; "were"; "do"; "does"; "did"; "has"; "have"; "had"; "any"; "есть" ])
                   (fun word -> match String.ends_with ~suffix:"?" trimmed with true -> Some word | false -> None);
                 Option.bind (List.nth_opt rest 0) (function "ли" -> Some "ли" | _ -> None);
                 Option.map (String.concat " ") (opens [ [ "tell"; "me" ] ]);
               ])
    in
    match (request, asked, scope) with
    | Some _, _, _ -> Follow trimmed
    | None, Some question, _ -> Question question
    | None, None, Conversation when String.ends_with ~suffix:"?" trimmed -> Question trimmed
    | None, None, _ -> Follow trimmed
  in
  match (trimmed, words) with
  | "", _ -> Follow trimmed
  | "?", _ -> Question trimmed
  | _, first_word :: _ when String.length first_word > 1 && first_word.[0] = '@' ->
      let name = String.sub first_word 1 (String.length first_word - 1) in
      let raw = String.split_on_char ' ' trimmed in
      Addressed { name; rest = String.trim (String.concat " " (List.tl raw)) }
  | _ -> (
      match (budgeted, amount, cheaper && (modelled || Option.is_some model_named), model_named) with
      | true, Some budget, _, _ -> Setting (Budget budget)
      | _, _, true, _ -> Setting Cheaper_model
      | _, _, false, Some name when modelled || starts [ "use"; "switch"; "используй"; "возьми"; "переключ"; "смени"; "поставь" ] -> Setting (Use_model name)
      | _ -> (
          match (freely, first, grant ()) with
          | true, _, Some grant -> Setting (Run_freely grant)
          | false, true, Some grant -> Setting (Ask_first grant)
          | _ -> (
              match (placing, team, own) with
              | true, true, _ -> Setting (Land_in Shared)
              | true, false, true -> Setting (Land_in Personal)
              | _ -> plain)))
