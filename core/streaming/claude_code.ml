let flags = [ "--output-format"; "stream-json"; "--include-partial-messages"; "--verbose" ]

let parsed line =
  let open Yojson.Safe.Util in
  match String.trim line with
  | "" -> []
  | trimmed -> (
      match Yojson.Safe.from_string trimmed with
      | exception Yojson.Json_error _ -> [ Event.Unreadable line ]
      | json -> (
          let text key json = to_string_option (member key json) in
          try
            match text "type" json with
            | Some "stream_event" -> Messages.events_of (member "event" json)
            | Some "assistant" -> (
                match
                  List.filter_map
                    (fun block ->
                      match text "type" block with
                      | Some "tool_use" -> Some (Event.Tool { name = Option.value ~default:"" (text "name" block); input = member "input" block })
                      | Some _ | None -> None)
                    (Option.value ~default:[] (to_option to_list (member "content" (member "message" json))))
                with
                | [] -> [ Event.Other json ]
                | tools -> tools)
            | Some "result" -> (
                match (member "is_error" json, text "result" json) with
                | `Bool true, said -> [ Event.Failed { code = Option.value ~default:"error" (text "subtype" json); message = Option.value ~default:"" said } ]
                | _, said -> [ Event.Result { text = Option.value ~default:"" said; usage = Event.usage_of_json (member "usage" json) } ])
            | Some _ | None -> [ Event.Other json ]
          with Type_error _ -> [ Event.Other json ]))
