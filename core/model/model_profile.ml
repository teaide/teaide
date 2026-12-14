open Protocol

let project_file project = Filename.concat (Filename.concat project ".teaide") "model.json"

let local_file ~project name =
  let home = Option.value ~default:"." (Sys.getenv_opt "HOME") in
  let config =
    match (Sys.getenv_opt "TEAIDE_CONFIG", Sys.getenv_opt "XDG_CONFIG_HOME") with
    | Some path, _ when path <> "" -> path
    | _, Some path when path <> "" -> Filename.concat path "teaide"
    | _ -> Filename.concat (Filename.concat home ".config") "teaide"
  in
  let project = try Unix.realpath project with Unix.Unix_error _ -> project in
  List.fold_left Filename.concat config [ "model"; Digest.to_hex (Digest.string project); name ]

let nonempty value =
  match String.trim value with "" -> None | trimmed -> Some trimmed

let read path =
  match Yojson.Safe.from_file path with
  | `Assoc _ as json -> Some json
  | _ -> None
  | exception (Sys_error _ | Yojson.Json_error _) -> None

let today path ~convert rewriting =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ -> None
  | was -> (
      match Yojson.Safe.from_string was with
      | `Assoc _ as json ->
          let seen = Older.seen ~convert json in
          Some
            (match rewriting with
            | `Rewritten -> Older.document ~printed:`Indented ~path ~was seen
            | `Left -> Older.found seen)
      | _ | (exception Yojson.Json_error _) -> None)

let text key json =
  match Yojson.Safe.Util.member key json with `String value -> nonempty value | _ -> None

let stored_key ~project ~file ~variable =
  let stored =
    try In_channel.with_open_bin (local_file ~project file) (fun channel -> nonempty (In_channel.input_all channel))
    with Sys_error _ -> None
  in
  match stored with Some _ -> stored | None -> Option.bind (Sys.getenv_opt variable) nonempty

let anthropic_key ~project = stored_key ~project ~file:"anthropic-key" ~variable:"ANTHROPIC_API_KEY"
let openai_key ~project = stored_key ~project ~file:"openai-key" ~variable:"OPENAI_API_KEY"

let provider = function
  | Codex_model _ -> "codex"
  | Claude_model _ -> "claude"
  | Anthropic_model _ -> "anthropic"
  | Openai_model _ -> "openai"
  | Replay_model _ -> "replay"

let fields = function
  | Codex_model { model; effort } ->
      [ ("provider", `String "codex"); ("model", `String model); ("effort", `String effort) ]
  | Claude_model { model } ->
      [ ("provider", `String "claude"); ("model", `String model) ]
  | Anthropic_model { model } ->
      [ ("provider", `String "anthropic"); ("model", `String model) ]
  | Openai_model { base_url; model } ->
      [ ("provider", `String "openai"); ("base_url", `String base_url); ("model", `String model) ]
  | Replay_model { script } ->
      [ ("provider", `String "replay"); ("script", `String script) ]

let settings ~project =
  let label = function
    | Codex_model { model; _ } | Claude_model { model } | Anthropic_model { model } | Openai_model { model; _ } -> model
    | Replay_model _ -> "Replay"
  in
  let json =
    Option.value ~default:(`Assoc [])
      (today (project_file project) ~convert:(Older.value Older.model_settings) (match Trust.standing ~project with Trusted -> `Rewritten | Untrusted _ -> `Left))
  in
  let model = text "model" json in
  let default_choice =
    match text "provider" json with
    | Some "codex" ->
        Option.map (fun model -> Codex_model { model; effort = Option.value ~default:"xhigh" (text "effort" json) }) model
    | Some "claude" -> Option.map (fun model -> Claude_model { model }) model
    | Some "anthropic" -> Some (Anthropic_model { model = Option.value ~default:"claude-opus-5-5" model })
    | Some "openai" -> Option.bind (text "base_url" json) (fun base_url -> Option.map (fun model -> Openai_model { base_url; model }) model)
    | Some "replay" -> Some (Replay_model { script = Option.value ~default:".teaide/model.json" (text "script" json) })
    | Some _ | None -> None
  in
  let profiles =
    match Yojson.Safe.Util.member "profiles" json with
    | `List rows -> List.filter_map (fun row -> Result.to_option (configured_model_parsed row)) rows
    | _ -> Option.to_list default_choice
  in
  {
    default_label = (match default_choice with Some choice -> Some (label choice) | None -> text "command" json);
    default_choice;
    profiles;
    anthropic_key = (match anthropic_key ~project with None -> Key_required | Some _ -> Key_available);
    dictation = Dictation.settings ();
  }

let managed ~project =
  Option.bind (read (project_file project)) (fun json ->
      match Yojson.Safe.Util.member "profiles" json with `List profiles -> Some profiles | _ -> None)

let write path content =
  let rec make dir =
    match Unix.mkdir dir 0o700 with
    | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
    | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
        make (Filename.dirname dir);
        make dir
  in
  try
    let dir = Filename.dirname path in
    make dir;
    let temporary, channel = Filename.open_temp_file ~perms:0o600 ~temp_dir:dir ".model-" ".part" in
    Fun.protect
      ~finally:(fun () -> try Sys.remove temporary with Sys_error _ -> ())
      (fun () ->
        Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel content);
        Sys.rename temporary path);
    Ok ()
  with Sys_error reason | Unix.Unix_error (_, _, reason) -> Error reason

let configure ~project choice key =
  let missing selected = Option.to_result ~none:"Complete the model settings before saving." selected in
  let parsed =
    match choice with
    | Codex_model { model; effort } ->
        missing (Option.bind (nonempty model) (fun model ->
            match List.find_opt (String.equal effort) [ "medium"; "high"; "xhigh" ] with
            | Some effort -> Some (Codex_model { model; effort })
            | None -> None))
    | Claude_model { model } -> missing (Option.map (fun model -> Claude_model { model }) (nonempty model))
    | Anthropic_model { model } -> missing (Option.map (fun model -> Anthropic_model { model }) (nonempty model))
    | Openai_model { base_url; model } ->
        Result.bind (missing (Option.bind (nonempty model) (fun model -> Option.map (fun base_url -> (base_url, model)) (nonempty base_url)))) (fun (base_url, model) ->
            match List.exists (fun scheme -> String.starts_with ~prefix:scheme base_url) [ "http://"; "https://" ] with
            | true -> Ok (Openai_model { base_url; model })
            | false -> Error "Enter the endpoint's base URL, starting with http:// or https://.")
    | Replay_model { script } ->
        Result.bind (missing (nonempty script)) (fun script ->
            let path = if Filename.is_relative script then Filename.concat project script else script in
            Option.to_result ~none:"Choose a readable Replay file containing recorded replies."
              (Option.map (fun _ -> Replay_model { script }) (read path)))
  in
  Result.bind parsed (fun choice ->
      let key =
        match choice with Anthropic_model _ | Openai_model _ -> Option.bind key nonempty | Codex_model _ | Claude_model _ | Replay_model _ -> None
      in
      let kept_key =
        match (choice, key, anthropic_key ~project) with
        | Anthropic_model _, Some key, _ -> write (local_file ~project "anthropic-key") key
        | Anthropic_model _, None, None -> Error "Enter an Anthropic API key."
        | Openai_model _, Some key, _ -> write (local_file ~project "openai-key") key
        | _ -> Ok ()
      in
      Result.bind kept_key (fun () ->
          let path = project_file project in
          let existing = match read path with Some (`Assoc fields) -> fields | _ -> [] in
          let profiles = choice :: List.filter (fun old -> provider old <> provider choice) (settings ~project).profiles in
          let managed = ("profiles", `List (List.map (fun profile -> (configured_model_to_json profile :> Yojson.Safe.t)) profiles)) :: fields choice in
          let retained =
            List.filter (fun (key, _) -> not (List.mem key [ "profiles"; "provider"; "model"; "base_url"; "command"; "args"; "output"; "effort"; "script" ])) existing
          in
          Result.map (fun () -> settings ~project)
            (Trust.rewrite ~project (fun () -> write path (Yojson.Safe.pretty_to_string (`Assoc (managed @ retained)) ^ "\n")))))

let session_key = function
  | Goal_session { goal = Goal_id goal } -> "goal:" ^ goal
  | Thread_session { conversation = Conversation_id thread } -> "thread:" ^ thread

let chosen ~project =
  let convert = function
    | `Assoc rows -> `Assoc (List.map (fun (session, choice) -> (session, Older.value (Variant "configured_model") choice)) rows)
    | other -> other
  in
  match today (local_file ~project "chats.json") ~convert `Rewritten with Some (`Assoc rows) -> rows | Some _ | None -> []

let choice ~project session =
  Option.bind (List.assoc_opt (session_key session) (chosen ~project)) (fun choice -> Result.to_option (configured_model_parsed choice))

let record ~project session selected =
  let others = List.remove_assoc (session_key session) (chosen ~project) in
  write
    (local_file ~project "chats.json")
    (Yojson.Safe.pretty_to_string
       (`Assoc
         (Option.fold ~none:others
            ~some:(fun selected -> (session_key session, (configured_model_to_json selected :> Yojson.Safe.t)) :: others)
            selected))
    ^ "\n")

let choose ~project session selection =
  match selection with
  | None -> record ~project session None
  | Some profile ->
      Option.fold ~none:(Error "Configure this provider in project model settings first.")
        ~some:(fun configured ->
          record ~project session
            (Some
               (match (configured, profile) with
               | Codex_model { effort; _ }, Codex_model { model; _ } -> Codex_model { model; effort }
               | Replay_model _, Replay_model _ -> configured
               | _ -> profile)))
        (List.find_opt (fun configured -> provider configured = provider profile) (settings ~project).profiles)
