type provider =
  | Anthropic of { model : string }
  | Endpoint of { base_url : string; model : string }
  | Command of { command : string }
  | Replay of { script : string }
type key = Not_needed | In_environment of string | Kept | Missing of string
type t = Unset | Unreadable of string | Set of { provider : provider; key : key }

let anthropic_key () =
  let variable = "ANTHROPIC_API_KEY" in
  Option.fold ~none:(Missing variable) ~some:(function "" -> Missing variable | _ -> In_environment variable) (Sys.getenv_opt variable)

let key_fields = function
  | Not_needed -> [ ("key", `String "not_needed") ]
  | In_environment variable -> [ ("key", `String "present"); ("variable", `String variable) ]
  | Kept -> [ ("key", `String "present"); ("variable", `String "TeaIDE Settings") ]
  | Missing variable -> [ ("key", `String "missing"); ("variable", `String variable) ]

let read ~project =
  let file = List.fold_left Filename.concat project [ ".teaide"; "model.json" ] in
  match Yojson.Safe.from_file file with
  | exception Sys_error _ -> Unset
  | exception Yojson.Json_error report -> Unreadable report
  | (`Assoc _ as json) -> (
      let text key = match Yojson.Safe.Util.member key json with `String value when value <> "" -> Some value | _ -> None in
      match text "provider" with
      | Some "anthropic" ->
          let key =
            match (anthropic_key (), Model.key_state ~project) with
            | Missing _, Protocol.Key_available -> Kept
            | key, _ -> key
          in
          Set { provider = Anthropic { model = Option.value ~default:"claude-opus-5-5" (text "model") }; key }
      | Some "openai" ->
          Option.fold ~none:(Unreadable "an OpenAI-compatible model needs base_url and model")
            ~some:(fun (base_url, model) ->
              Set
                {
                  provider = Endpoint { base_url; model };
                  key =
                    (match (Sys.getenv_opt "OPENAI_API_KEY", Model.endpoint_key_state ~project) with
                    | Some key, _ when key <> "" -> In_environment "OPENAI_API_KEY"
                    | _, Protocol.Key_available -> Kept
                    | _, Key_required -> Not_needed);
                })
            (Option.bind (text "base_url") (fun base_url -> Option.map (fun model -> (base_url, model)) (text "model")))
      | Some "command" -> Option.fold ~none:(Unreadable "the command provider names no command") ~some:(fun command -> Set { provider = Command { command }; key = Not_needed }) (text "command")
      | Some (("claude" | "codex") as command) -> Set { provider = Command { command }; key = Not_needed }
      | Some "replay" -> Set { provider = Replay { script = Option.value ~default:"model.json" (text "script") }; key = Not_needed }
      | Some other -> Unreadable ("unknown provider " ^ other)
      | None -> Unreadable "no provider")
  | _ -> Unreadable "expected an object"

let to_json = function
  | Unset -> `Assoc [ ("state", `String "unset") ]
  | Unreadable reason -> `Assoc [ ("state", `String "unreadable"); ("reason", `String reason) ]
  | Set { provider; key } ->
      `Assoc
        ([ ("state", `String "set") ]
        @ (match provider with
          | Anthropic { model } -> [ ("provider", `String "anthropic"); ("model", `String model) ]
          | Endpoint { base_url; model } -> [ ("provider", `String "openai"); ("base_url", `String base_url); ("model", `String model) ]
          | Command { command } -> [ ("provider", `String "command"); ("command", `String command) ]
          | Replay { script } -> [ ("provider", `String "replay"); ("script", `String (Filename.basename script)) ])
        @ key_fields key)

let environment () = `Assoc [ ("anthropic", `Assoc (key_fields (anthropic_key ()))) ]
