let events_of json =
  let open Yojson.Safe.Util in
  let text key json = match member key json with `String text when text <> "" -> Some text | _ -> None in
  try
    match member "error" json with
    | `Assoc _ as error ->
        [
          Event.Failed
            {
              code =
                (match member "code" error with
                | `String code -> code
                | `Int code -> string_of_int code
                | _ -> Option.value ~default:"error" (text "type" error));
              message = Option.value ~default:"" (text "message" error);
            };
        ]
    | `String message -> [ Failed { code = "error"; message } ]
    | _ ->
        let choice = match member "choices" json with `List (choice :: _) -> choice | _ -> `Null in
        let delta = match choice with `Null -> `Null | choice -> member "delta" choice in
        let pieces =
          match delta with
          | `Null -> []
          | delta ->
              List.filter_map Fun.id
                [
                  Option.map (fun piece -> Event.Thinking piece) (Option.fold ~none:(text "reasoning" delta) ~some:Option.some (text "reasoning_content" delta));
                  Option.map (fun piece -> Event.Text piece) (text "content" delta);
                ]
        in
        let stopped =
          match choice with
          | `Null -> []
          | choice -> (
              match text "finish_reason" choice with
              | Some "length" -> [ Event.Stopped "max_tokens" ]
              | Some "content_filter" -> [ Refused "content_filter" ]
              | Some "stop" -> [ Stopped "end_turn" ]
              | Some reason -> [ Stopped reason ]
              | None -> [])
        in
        let usage =
          match member "usage" json with
          | `Assoc _ as usage ->
              let count key json = Option.value ~default:0 (to_int_option (member key json)) in
              let cached = match member "prompt_tokens_details" usage with `Assoc _ as details -> count "cached_tokens" details | _ -> 0 in
              [ Event.Usage { Llm.input = max 0 (count "prompt_tokens" usage - cached); cached; output = count "completion_tokens" usage; written = 0 } ]
          | _ -> []
        in
        match pieces @ stopped @ usage with [] -> [ Other json ] | events -> events
  with Type_error _ -> [ Other json ]

let parsed line =
  let json body = match Yojson.Safe.from_string body with json -> events_of json | exception Yojson.Json_error _ -> [ Event.Unreadable line ] in
  match String.starts_with ~prefix:"data:" line with
  | true -> ( match String.trim (String.sub line 5 (String.length line - 5)) with "[DONE]" -> [] | body -> json body)
  | false -> ( match String.starts_with ~prefix:"{" (String.trim line) with true -> json line | false -> [])
