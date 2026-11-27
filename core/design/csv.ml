type error = Unclosed_quote of int

let parse text =
  let length = String.length text and field = Buffer.create 64 in
  let rec plain at fields records =
    match (at < length, if at < length then text.[at] else ' ') with
    | false, _ -> (
        let fields = Buffer.contents field :: fields in
        Buffer.clear field;
        match fields with [ "" ] -> Ok (List.rev records) | _ -> Ok (List.rev (List.rev fields :: records)))
    | true, ',' ->
        let fields = Buffer.contents field :: fields in
        Buffer.clear field;
        plain (at + 1) fields records
    | true, ('\n' | '\r') ->
        let next = if text.[at] = '\r' && at + 1 < length && text.[at + 1] = '\n' then at + 2 else at + 1 in
        let fields = Buffer.contents field :: fields in
        Buffer.clear field;
        plain next [] (List.rev fields :: records)
    | true, '"' when Buffer.length field = 0 -> quoted (at + 1) fields records
    | true, c ->
        Buffer.add_char field c;
        plain (at + 1) fields records
  and quoted at fields records =
    match (at < length, at + 1 < length) with
    | false, _ -> Error (`Csv (Unclosed_quote (List.length records + 1)))
    | true, true when text.[at] = '"' && text.[at + 1] = '"' ->
        Buffer.add_char field '"';
        quoted (at + 2) fields records
    | true, _ when text.[at] = '"' -> plain (at + 1) fields records
    | true, _ ->
        Buffer.add_char field text.[at];
        quoted (at + 1) fields records
  in
  plain 0 [] []

let print records =
  let cell value =
    match String.exists (function ',' | '"' | '\n' | '\r' -> true | _ -> false) value with
    | true -> "\"" ^ String.concat "\"\"" (String.split_on_char '"' value) ^ "\""
    | false -> value
  in
  String.concat "" (List.map (fun fields -> String.concat "," (List.map cell fields) ^ "\n") records)
