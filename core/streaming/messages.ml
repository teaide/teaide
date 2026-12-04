let events_of json =
  let open Yojson.Safe.Util in
  let text key json = to_string_option (member key json) in
  try
    match text "type" json with
    | Some "content_block_delta" -> (
        let delta = member "delta" json in
        match (text "type" delta, text "thinking" delta, text "text" delta) with
        | Some "thinking_delta", Some piece, _ -> [ Event.Thinking piece ]
        | Some "text_delta", _, Some piece -> [ Text piece ]
        | _ -> [ Other json ])
    | Some "content_block_start" -> (
        let block = member "content_block" json in
        match (text "type" block, text "thinking" block, text "text" block) with
        | Some "thinking", Some piece, _ when piece <> "" -> [ Event.Thinking piece ]
        | Some "text", _, Some piece when piece <> "" -> [ Text piece ]
        | _ -> [ Other json ])
    | Some "message_start" -> [ Usage (Event.usage_of_json (member "usage" (member "message" json))) ]
    | Some "message_delta" ->
        let stopped =
          match text "stop_reason" (member "delta" json) with
          | Some "refusal" -> [ Event.Refused (Option.value ~default:"" (text "category" (member "stop_details" (member "delta" json)))) ]
          | Some reason -> [ Stopped reason ]
          | None -> []
        in
        (match member "usage" json with `Null -> [] | usage -> [ Event.Usage (Event.usage_of_json usage) ]) @ stopped
    | Some "error" ->
        let error = member "error" json in
        [ Failed { code = Option.value ~default:"error" (text "type" error); message = Option.value ~default:"" (text "message" error) } ]
    | Some _ | None -> [ Other json ]
  with Type_error _ -> [ Other json ]

let parsed line =
  let json body = match Yojson.Safe.from_string body with json -> events_of json | exception Yojson.Json_error _ -> [ Event.Unreadable line ] in
  match String.starts_with ~prefix:"data:" line with
  | true -> json (String.trim (String.sub line 5 (String.length line - 5)))
  | false -> ( match String.starts_with ~prefix:"{" (String.trim line) with true -> json line | false -> [])
