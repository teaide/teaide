let fillers =
  [ "the"; "my"; "a"; "an"; "up"; "panel"; "pane"; "please"; "on"; "at"; "to"; "in"; "of"; "with"; "for"; "me"; "панель"; "пожалуйста"; "мне"; "на"; "с"; "со"; "для"; "за"; "к"; "ко"; "про"; "back"; "about" ]

let letters word =
  let rec go at found =
    match at >= String.length word with
    | true -> Array.of_list (List.rev found)
    | false ->
        let decoded = String.get_utf_8_uchar word at in
        go (at + Uchar.utf_decode_length decoded) (Uchar.utf_decode_uchar decoded :: found)
  in
  go 0 []

let words text =
  let lowered = Sessions.Words.lowered text in
  let buffer = Buffer.create (String.length lowered) in
  let rec walk at =
    match at < String.length lowered with
    | false -> ()
    | true -> (
        match lowered.[at] with
        | ',' | '!' | '?' | ';' | '"' | '(' | ')' | '[' | ']' | '{' | '}' | '`' | '\n' | '\t' | '\r' ->
            Buffer.add_char buffer ' ';
            walk (at + 1)
        | '\xE2' when at + 2 < String.length lowered && lowered.[at + 1] = '\x80' && (lowered.[at + 2] = '\x99' || lowered.[at + 2] = '\x98') ->
            Buffer.add_char buffer '\'';
            walk (at + 3)
        | '\xE2' when at + 2 < String.length lowered && lowered.[at + 1] = '\x80' && (lowered.[at + 2] = '\x9C' || lowered.[at + 2] = '\x9D') ->
            Buffer.add_char buffer ' ';
            walk (at + 3)
        | '\xC2' when at + 1 < String.length lowered && (lowered.[at + 1] = '\xAB' || lowered.[at + 1] = '\xBB') ->
            Buffer.add_char buffer ' ';
            walk (at + 2)
        | c ->
            Buffer.add_char buffer c;
            walk (at + 1))
  in
  walk 0;
  let rec trimmed word =
    let n = String.length word in
    match n with
    | 0 -> word
    | _ -> (
        match (word.[n - 1], word.[0]) with
        | ('.' | ':' | '\''), _ -> trimmed (String.sub word 0 (n - 1))
        | _, '\'' -> trimmed (String.sub word 1 (n - 1))
        | _ when String.ends_with ~suffix:"'s" word -> trimmed (String.sub word 0 (n - 2))
        | _ -> word)
  in
  List.filter_map (fun word -> match trimmed word with "" -> None | kept -> Some kept) (String.split_on_char ' ' (Buffer.contents buffer))

let key text = String.concat " " (List.filter (fun word -> not (List.mem word fillers)) (words text))

let of_module name =
  let n = String.length name in
  let buffer = Buffer.create (n + 4) in
  String.iteri
    (fun at c ->
      let upper i = i >= 0 && i < n && Char.uppercase_ascii name.[i] = name.[i] && Char.lowercase_ascii name.[i] <> name.[i] in
      let lower i = i >= 0 && i < n && Char.lowercase_ascii name.[i] = name.[i] && Char.uppercase_ascii name.[i] <> name.[i] in
      let digit i = i >= 0 && i < n && name.[i] >= '0' && name.[i] <= '9' in
      (match at > 0 && upper at && (lower (at - 1) || digit (at - 1) || (upper (at - 1) && lower (at + 1))) with
      | true -> Buffer.add_char buffer ' '
      | false -> ());
      match c with '_' | '-' -> Buffer.add_char buffer ' ' | c -> Buffer.add_char buffer (Char.lowercase_ascii c))
    name;
  String.concat " " (List.filter (fun word -> word <> "") (String.split_on_char ' ' (Buffer.contents buffer)))

let doc_of_source source =
  let find_from at piece =
    let n = String.length piece in
    let rec look i = match i + n > String.length source with true -> None | false -> if String.sub source i n = piece then Some i else look (i + 1) in
    look at
  in
  Option.bind
    (Option.fold ~none:(find_from 0 "\nmodule ") ~some:Option.some (match String.starts_with ~prefix:"module " source with true -> Some 0 | false -> None))
    (fun declared ->
      let ends = Option.value ~default:(String.length source) (find_from declared "\nimport ") in
      Option.bind (find_from declared "{-|") (fun opens ->
          match opens < ends with
          | false -> None
          | true ->
              Option.map
                (fun closes ->
                  String.trim (String.map (function '\n' | '\t' -> ' ' | c -> c) (String.sub source (opens + 3) (closes - opens - 3))))
                (find_from opens "-}")))

let of_doc doc =
  let clause =
    let stops = [ '('; ':'; ','; '.'; ';' ] in
    let rec cut at = match at >= String.length doc with true -> at | false -> if List.mem doc.[at] stops then at else cut (at + 1) in
    String.sub doc 0 (cut 0)
  in
  let owner word = String.ends_with ~suffix:"'s" word || String.ends_with ~suffix:"\xE2\x80\x99s" word in
  let named =
    List.fold_left
      (fun kept word -> match owner word with true -> [] | false -> kept @ [ word ])
      []
      (String.split_on_char ' ' (Sessions.Words.lowered (String.trim clause)))
  in
  let kept = List.filter (fun word -> not (List.mem word [ "the"; "a"; "an" ])) (List.concat_map words named) in
  match List.length kept with 1 | 2 | 3 | 4 -> Some (String.concat " " kept) | _ -> None

let distance first second =
  let a = letters first and b = letters second in
  let n = Array.length a and m = Array.length b in
  let table = Array.make_matrix (n + 1) (m + 1) 0 in
  for i = 0 to n do
    table.(i).(0) <- i
  done;
  for j = 0 to m do
    table.(0).(j) <- j
  done;
  for i = 1 to n do
    for j = 1 to m do
      let cost = match Uchar.equal a.(i - 1) b.(j - 1) with true -> 0 | false -> 1 in
      let best = min (min (table.(i - 1).(j) + 1) (table.(i).(j - 1) + 1)) (table.(i - 1).(j - 1) + cost) in
      table.(i).(j) <-
        (match i > 1 && j > 1 && Uchar.equal a.(i - 1) b.(j - 2) && Uchar.equal a.(i - 2) b.(j - 1) with
        | true -> min best (table.(i - 2).(j - 2) + 1)
        | false -> best)
    done
  done;
  table.(n).(m)

let bound word = match Array.length (letters word) with n when n < 4 -> 0 | n when n <= 6 -> 1 | _ -> 2

let fits token word =
  let stems =
    [
      ("тест", "test"); ("сборк", "build"); ("индекс", "index"); ("бюджет", "budget"); ("терминал", "terminal"); ("ошибк", "error"); ("лог", "log");
      ("сервер", "server"); ("деплой", "deploy"); ("файл", "file"); ("ревью", "review"); ("коммент", "comment"); ("тред", "thread"); ("виджет", "widget");
      ("агент", "agent"); ("расход", "spen"); ("поиск", "search"); ("график", "chart"); ("задач", "task"); ("проблем", "problem");
    ]
  in
  token = word
  || (Array.length (letters token) >= 4 && String.starts_with ~prefix:token word)
  || (Array.length (letters word) >= 4 && String.starts_with ~prefix:word token)
  || (bound token > 0 && distance token word <= bound token)
  || List.exists
       (fun (russian, english) ->
         (String.starts_with ~prefix:russian token && String.starts_with ~prefix:english word)
         || (String.starts_with ~prefix:russian word && String.starts_with ~prefix:english token))
       stems
