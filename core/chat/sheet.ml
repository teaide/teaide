type damage = { line : int; reason : reason }
and reason = Not_json of string | Not_event of Event.refusal

let write events =
  String.concat ""
    (List.map
       (fun event -> Yojson.Safe.to_string (Event.to_json event) ^ "\n")
       (List.sort_uniq Event.compare events))

let read text =
  let marker line = List.exists (fun prefix -> String.starts_with ~prefix line) [ "<<<<<<<"; "======="; ">>>>>>>"; "|||||||" ] in
  let events, damages =
    List.fold_left
      (fun (events, damages) (line, raw) ->
        let text = String.trim raw in
        if text = "" || marker text then (events, damages)
        else
          match Yojson.Safe.from_string text with
          | exception Yojson.Json_error report -> (events, { line; reason = Not_json report } :: damages)
          | json -> (
              match Event.of_json json with
              | Ok event -> (event :: events, damages)
              | Error (`Event refusal) -> (events, { line; reason = Not_event refusal } :: damages)))
      ([], [])
      (List.mapi (fun at raw -> (at + 1, raw)) (String.split_on_char '\n' text))
  in
  (List.rev events, List.rev damages)
