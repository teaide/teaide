type entry = { host : string; port : int option }

let parsed text =
  let plain value =
    match (value, String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' | ':' -> true | _ -> false) value) with
    | "", _ | _, false -> None
    | _, true -> Some value
  in
  let named name =
    match (String.length name > 2 && name.[0] = '[', String.rindex_opt name ']') with
    | true, Some close when close + 2 < String.length name && name.[close + 1] = ':' ->
        let port = String.sub name (close + 2) (String.length name - close - 2) in
        Option.bind (plain (String.sub name 1 (close - 1))) (fun host ->
            Option.bind
              (match String.for_all (function '0' .. '9' -> true | _ -> false) port with true -> int_of_string_opt port | false -> None)
              (fun number -> match number >= 1 && number <= 65535 with true -> Some { host; port = Some number } | false -> None))
    | _, _ -> Option.map (fun host -> { host; port = None }) (plain name)
  in
  List.fold_left
    (fun found line ->
      match List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' | '\r' -> ' ' | c -> c) line)) with
      | first :: _ :: _ when not (String.starts_with ~prefix:"#" first || String.starts_with ~prefix:"@" first || String.starts_with ~prefix:"|" first) ->
          List.fold_left (fun found entry -> match List.mem entry found with true -> found | false -> found @ [ entry ]) found (List.filter_map named (String.split_on_char ',' first))
      | _ -> found)
    [] (String.split_on_char '\n' text)
