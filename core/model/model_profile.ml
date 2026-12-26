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

let read path = match Yojson.Safe.from_file path with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None

let today path ~convert rewriting =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ -> None
  | was -> (
      match Yojson.Safe.from_string was with
      | exception Yojson.Json_error _ -> None
      | json ->
          let seen = Older.seen ~convert json in
          Some
            (match rewriting with
            | `Rewritten -> Older.document ~printed:`Indented ~path ~was seen
            | `Left -> Older.found seen))

let stored_key ~project ~file ~variable =
  let stored =
    try In_channel.with_open_bin (local_file ~project file) (fun channel -> nonempty (In_channel.input_all channel))
    with Sys_error _ -> None
  in
  match stored with Some _ -> stored | None -> Option.bind (Sys.getenv_opt variable) nonempty

let anthropic_key ~project = stored_key ~project ~file:"anthropic-key" ~variable:"ANTHROPIC_API_KEY"
let openai_key ~project = stored_key ~project ~file:"openai-key" ~variable:"OPENAI_API_KEY"
let brand_file brand = Filename.concat "keys" (Protocol.model_brand_name brand)
let brand_key ~project brand = stored_key ~project ~file:(brand_file brand) ~variable:(Model_brand.variable brand)

let settings ~project =
  let label = function
    | Codex_model { model; _ } | Claude_model { model } | Anthropic_model { model } | Brand_model { model; _ } | Openai_model { model; _ } -> model
    | Command_model { command; _ } -> Filename.basename command
    | Replay_model _ -> "Replay"
  in
  let file =
    Option.value ~default:Model_file.empty
      (Option.bind
         (today (project_file project) ~convert:(Older.value Older.model_settings) (match Trust.standing ~project with Trusted -> `Rewritten | Untrusted _ -> `Left))
         Model_file.read)
  in
  let said text = Option.bind text nonempty in
  let model = said file.model in
  let default_choice =
    Option.bind (Option.bind (Model_file.in_build Build.current file) Model_file.said) (function
      | Known Codex -> Option.map (fun model -> Codex_model { model; effort = Option.value ~default:"xhigh" (said file.effort) }) model
      | Known Claude -> Option.map (fun model -> Claude_model { model }) model
      | Known Anthropic -> Some (Anthropic_model { model = Option.value ~default:Model_file.anthropic_model model })
      | Known Openai ->
          Option.bind model (fun model ->
              Option.fold
                ~none:(Option.map (fun base_url -> Openai_model { base_url; model }) (said file.base_url))
                ~some:(fun brand -> Some (Brand_model { brand; model }))
                file.brand)
      | Known Command -> Option.map (fun command -> Command_model { command; args = Option.value ~default:[] file.args }) (said file.command)
      | Known Replay -> Some (Replay_model { script = Option.value ~default:".teaide/model.json" (said file.script) })
      | Unknown _ -> None)
  in
  {
    default_label = Option.map label default_choice;
    default_choice;
    profiles = List.filter_map (fun choice -> Result.to_option (Model_file.offered Build.current choice)) (Option.value ~default:(Option.to_list default_choice) file.profiles);
    anthropic_key = (match anthropic_key ~project with None -> Key_required | Some _ -> Key_available);
    keyed = List.filter_map (fun brand -> Option.map (fun _ -> brand) (brand_key ~project brand)) all_of_model_brand;
    build = (match Build.current with Release -> Release_build | Development _ -> Development_build);
    dictation = Dictation.settings ();
    offered = Offers.known ~anthropic_key:(anthropic_key ~project);
  }

let managed ~project = Option.bind (Option.bind (read (project_file project)) Model_file.read) (fun file -> file.profiles)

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

let configured ~project choice key =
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
    | Brand_model { brand; model } -> missing (Option.map (fun model -> Brand_model { brand; model }) (nonempty model))
    | Openai_model { base_url; model } ->
        Result.bind (missing (Option.bind (nonempty model) (fun model -> Option.map (fun base_url -> (base_url, model)) (nonempty base_url)))) (fun (base_url, model) ->
            match List.exists (fun scheme -> String.starts_with ~prefix:scheme base_url) [ "http://"; "https://" ] with
            | true -> Ok (Openai_model { base_url; model })
            | false -> Error "Enter the endpoint's base URL, starting with http:// or https://.")
    | Command_model { command; args } ->
        Option.to_result ~none:"Enter the command TeaIDE runs."
          (Option.map (fun command -> Command_model { command; args = List.filter_map nonempty args }) (nonempty command))
    | Replay_model { script } ->
        Result.bind (missing (nonempty script)) (fun script ->
            let path = if Filename.is_relative script then Filename.concat project script else script in
            Option.to_result ~none:"Choose a readable Replay file containing recorded replies."
              (Option.map (fun _ -> Replay_model { script }) (Option.bind (read path) Model_file.read)))
  in
  Result.bind (Result.bind parsed (Model_file.offered Build.current)) (fun choice ->
      let key = Option.bind key nonempty in
      let kept_key =
        match (choice, key) with
        | Anthropic_model _, Some key -> write (local_file ~project "anthropic-key") key
        | Anthropic_model _, None -> Option.fold ~none:(Error "Enter an Anthropic API key.") ~some:(fun _ -> Ok ()) (anthropic_key ~project)
        | Brand_model { brand; _ }, Some key -> write (local_file ~project (brand_file brand)) key
        | Brand_model { brand; _ }, None -> Option.fold ~none:(Error "Enter an API key.") ~some:(fun _ -> Ok ()) (brand_key ~project brand)
        | Openai_model _, Some key -> write (local_file ~project "openai-key") key
        | (Openai_model _ | Codex_model _ | Claude_model _ | Command_model _ | Replay_model _), _ -> Ok ()
      in
      Result.bind kept_key (fun () ->
          let path = project_file project in
          let profiles =
            choice :: List.filter (fun old -> not (Model_file.equal_source (Model_file.source old) (Model_file.source choice))) (settings ~project).profiles
          in
          let ours = Model_file.to_json { (Model_file.of_choice choice) with profiles = Some profiles } in
          let file = Option.fold ~none:(ours :> Yojson.Safe.t) ~some:(Derived.merged ~own:Model_file.own ours) (read path) in
          Result.map (fun () -> settings ~project)
            (Trust.rewrite ~project (fun () -> write path (Yojson.Safe.pretty_to_string file ^ "\n")))))

let session_key = function
  | Goal_session { goal = Goal_id goal } -> "goal:" ^ goal
  | Thread_session { conversation = Conversation_id thread } -> "thread:" ^ thread

(** Which models are kept: the ones chats answer with, or those of them that came along as a project's default. *)
type kept = Chats [@name "chats"] | Following [@name "following"] [@@deriving to_json] [@@compact_variants]

let kept_file ~project kept = local_file ~project (Derived.Word.said kept_to_json kept ^ ".json")

let chosen ~project kept : Derived.Foreign.t Derived.Keyed.t =
  Option.value ~default:(Derived.Keyed.Keyed [])
    (Option.bind
       (today (kept_file ~project kept) ~convert:(Older.each (Variant "configured_model")) `Rewritten)
       (fun json -> Result.to_option (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json)))

let choice ~project session =
  let (Keyed rows) = chosen ~project Chats in
  Option.bind (List.assoc_opt (session_key session) rows) (fun choice -> Result.to_option (Derived.Foreign.read configured_model_of_json choice))

type standing = Picked of configured_model | Followed of configured_model

let standing ~project session =
  let (Keyed following) = chosen ~project Following in
  Option.map (fun model -> if List.mem_assoc (session_key session) following then Followed model else Picked model) (choice ~project session)

let keep ~project kept rows = write (kept_file ~project kept) (Yojson.Basic.pretty_to_string (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed rows)) ^ "\n")

let record ~project session standing =
  let key = session_key session in
  let set kept model =
    let (Derived.Keyed.Keyed rows) = chosen ~project kept in
    match (model, List.mem_assoc key rows) with
    | None, false -> Ok ()
    | _, _ ->
        let others = List.remove_assoc key rows in
        keep ~project kept (Option.fold ~none:others ~some:(fun model -> (key, Derived.Foreign.Foreign (configured_model_to_json model)) :: others) model)
  in
  let model, followed =
    match standing with None -> (None, None) | Some (Picked model) -> (Some model, None) | Some (Followed model) -> (Some model, Some model)
  in
  Result.bind (set Chats model) (fun () -> set Following followed)

let configure ~project choice key =
  Result.bind (configured ~project choice key) (fun settings ->
      let (Derived.Keyed.Keyed following) = chosen ~project Following and (Derived.Keyed.Keyed chats) = chosen ~project Chats in
      match (following, settings.default_choice) with
      | [], _ | _ :: _, None -> Ok settings
      | _ :: _, Some default ->
          let moved = List.map (fun (key, model) -> (key, if List.mem_assoc key following then Derived.Foreign.Foreign (configured_model_to_json default) else model)) in
          Result.map (fun () -> settings) (Result.bind (keep ~project Chats (moved chats)) (fun () -> keep ~project Following (moved following))))

let choose ~project session selection =
  match selection with
  | None -> record ~project session None
  | Some profile ->
      Result.bind (Model_file.offered Build.current profile) (fun profile ->
          Option.fold ~none:(Error "Configure this provider in project model settings first.")
            ~some:(fun configured ->
              record ~project session
                (Some
                   (Picked
                      (match (configured, profile) with
                      | Codex_model { effort; _ }, Codex_model { model; _ } -> Codex_model { model; effort }
                      | (Replay_model _, Replay_model _) | (Command_model _, Command_model _) -> configured
                      | _ -> profile))))
            (List.find_opt (fun configured -> Model_file.equal_source (Model_file.source configured) (Model_file.source profile)) (settings ~project).profiles))
