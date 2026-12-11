let parsed line =
  let field key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text key json = Yojson.Safe.Util.to_string_option (field key json) in
  match Yojson.Safe.from_string line with
  | exception Yojson.Json_error _ -> [ Event.Unreadable line ]
  | json -> (
      let item = field "item" json in
      match (text "type" json, text "type" item) with
      | Some "item.completed", Some "agent_message" ->
          List.map (fun message -> Event.Message message) (Option.to_list (text "text" item))
      | Some "item.started", Some ("command_execution" | "mcp_tool_call" | "web_search" as name) ->
          [ Event.Tool { name; input = `Null } ]
      | Some "turn.completed", _ ->
          (match field "usage" json with
          | `Assoc _ as usage ->
              let counts = Event.usage_of_json usage in
              let cached = Option.value ~default:0 (Yojson.Safe.Util.to_int_option (field "cached_input_tokens" usage)) in
              [ Event.Usage { counts with cached; input = max 0 (counts.input - cached) }; Event.Stopped "end_turn" ]
          | _ -> [ Event.Stopped "end_turn" ])
      | Some "turn.failed", _ ->
          [ Event.Failed { code = "turn_failed"; message = Option.value ~default:"Codex could not complete the turn." (text "message" (field "error" json)) } ]
      | _ -> [])
