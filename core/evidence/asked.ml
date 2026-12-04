let read ~now text =
  let lowered =
    let buffer = Buffer.create (String.length text) in
    let rec go at =
      match at < String.length text with
      | false -> Buffer.contents buffer
      | true -> (
          let decoded = String.get_utf_8_uchar text at in
          let code = Uchar.to_int (Uchar.utf_decode_uchar decoded) in
          let lower =
            match code with
            | _ when code >= 0x0410 && code <= 0x042F -> code + 0x20
            | 0x0401 -> 0x0451
            | _ when code < 0x80 -> Char.code (Char.lowercase_ascii (Char.chr code))
            | _ -> code
          in
          match Uchar.utf_decode_is_valid decoded with
          | true ->
              Buffer.add_utf_8_uchar buffer (Uchar.of_int lower);
              go (at + Uchar.utf_decode_length decoded)
          | false -> go (at + 1))
    in
    go 0
  in
  let words =
    List.filter (fun word -> word <> "")
      (String.split_on_char ' ' (String.map (function '.' | ',' | '!' | '?' | ':' | ';' | '"' | '\'' | '\n' | '\t' | '\r' -> ' ' | c -> c) lowered))
  in
  let verbs = [ "export"; "download"; "выгрузи"; "выгрузить"; "выгрузите"; "экспортируй"; "экспортировать"; "экспорт"; "скачай" ] in
  let nouns = [ "evidence"; "доказательства"; "доказательств"; "доказательствах" ] in
  let months =
    [
      ([ "january"; "jan"; "январь"; "января"; "январе" ], 1);
      ([ "february"; "feb"; "февраль"; "февраля"; "феврале" ], 2);
      ([ "march"; "mar"; "март"; "марта"; "марте" ], 3);
      ([ "april"; "apr"; "апрель"; "апреля"; "апреле" ], 4);
      ([ "may"; "май"; "мая"; "мае" ], 5);
      ([ "june"; "jun"; "июнь"; "июня"; "июне" ], 6);
      ([ "july"; "jul"; "июль"; "июля"; "июле" ], 7);
      ([ "august"; "aug"; "август"; "августа"; "августе" ], 8);
      ([ "september"; "sep"; "sept"; "сентябрь"; "сентября"; "сентябре" ], 9);
      ([ "october"; "oct"; "октябрь"; "октября"; "октябре" ], 10);
      ([ "november"; "nov"; "ноябрь"; "ноября"; "ноябре" ], 11);
      ([ "december"; "dec"; "декабрь"; "декабря"; "декабре" ], 12);
    ]
  in
  let rec pairs = function first :: (second :: _ as rest) -> (first, second) :: pairs rest | [ _ ] | [] -> [] in
  let named = List.find_map (fun word -> List.find_map (fun (names, number) -> match List.mem word names with true -> Some number | false -> None) months) words in
  let year = List.find_map (fun word -> match String.length word = 4 with true -> Option.bind (int_of_string_opt word) (fun year -> match year >= 1970 with true -> Some year | false -> None) | false -> None) words in
  let days = List.filter_map Day.of_string words in
  let relative =
    List.find_map
      (function
        | ("this" | "этот" | "текущий" | "этом" | "текущем"), ("month" | "месяц" | "месяце") -> Some `This
        | ("last" | "previous" | "прошлый" | "прошлом" | "предыдущий"), ("month" | "месяц" | "месяце") -> Some `Last
        | _ -> None)
      (pairs words)
  in
  match (List.exists (fun word -> List.mem word verbs) words, List.exists (fun word -> List.mem word nouns) words) with
  | false, _ | _, false -> None
  | true, true -> (
      match (days, named, relative) with
      | from :: until :: _, _, _ -> Result.to_option (Period.make ~from ~until)
      | [ day ], _, _ -> Result.to_option (Period.make ~from:day ~until:day)
      | [], Some number, _ -> Option.fold ~none:(Period.latest ~now number) ~some:(fun year -> Period.month ~year ~month:number) year
      | [], None, Some `Last -> Some (Period.last_month ~now)
      | [], None, (Some `This | None) -> Some (Period.this_month ~now))
