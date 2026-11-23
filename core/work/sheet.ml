type 'e damage = { line : int; reason : 'e reason }
and 'e reason = Not_json of string | Not_line of 'e

let write ~to_json ~compare events = String.concat "" (List.map (fun event -> Yojson.Safe.to_string (to_json event) ^ "\n") (List.sort_uniq compare events))

let read ~of_json text =
  let marker line = List.exists (fun prefix -> String.starts_with ~prefix line) [ "<<<<<<<"; "======="; ">>>>>>>"; "|||||||" ] in
  let events, damages =
    List.fold_left
      (fun (events, damages) (line, raw) ->
        let text = String.trim raw in
        if text = "" || marker text then (events, damages)
        else
          match Yojson.Safe.from_string text with
          | exception Yojson.Json_error report -> (events, { line; reason = Not_json report } :: damages)
          | json -> ( match of_json json with Ok event -> (event :: events, damages) | Error refusal -> (events, { line; reason = Not_line refusal } :: damages)))
      ([], [])
      (List.mapi (fun at raw -> (at + 1, raw)) (String.split_on_char '\n' text))
  in
  (List.rev events, List.rev damages)
