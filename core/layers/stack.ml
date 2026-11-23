type layer = { scope : Protocol.layer_scope; path : string; module_name : string; source : string }
type viewer = Owner | Member of { handle : string; layer : string option }

type t = {
  pack : string;
  viewer : viewer;
  starter : layer;
  layers : layer list;
  helpers : layer list;
  settings : Yojson.Safe.t Settings.t;
  locks : Yojson.Safe.t Settings.t;
}

type places = { config : string; project : string; pack : string; starter : string; viewer : viewer }

type error =
  | Starter_unreadable of { path : string; report : string }
  | Not_proposable of Protocol.layer_scope
  | Unsettled of Settings.error

type state = On | Kept of string | Broken of string | Above of string | Safe_mode
type culprit = Starter_broke | Layer_broke of int

type ('a, 'f) outcome =
  | Built of 'a
  | Kept_last_good of { running : 'a; culprit : culprit; failure : 'f }
  | Fell_back of { running : 'a; prefix : int; failure : 'f }
  | Unbuilt of 'f

let config () =
  let home = Option.value (Sys.getenv_opt "HOME") ~default:"." in
  match (Sys.getenv_opt "TEAIDE_CONFIG", Sys.getenv_opt "XDG_CONFIG_HOME") with
  | Some config, _ when config <> "" -> config
  | _, Some config when config <> "" -> Filename.concat config "teaide"
  | _ -> List.fold_left Filename.concat home [ ".config"; "teaide" ]

let person ~config = Filename.concat config "workspace"

let folder ~config = function
  | Owner -> person ~config
  | Member { handle; _ } -> List.fold_left Filename.concat config [ "people"; handle; "workspace" ]

let suffix = function
  | Owner -> ""
  | Member { handle; _ } -> String.concat "" (List.map String.capitalize_ascii (String.split_on_char '-' handle))

let project_id project =
  let real = match Unix.realpath project with real -> real | exception Unix.Unix_error _ -> project in
  Filename.basename real ^ "-" ^ String.sub (Digest.to_hex (Digest.string real)) 0 8

let here places =
  match places.viewer with
  | Owner -> List.fold_left Filename.concat places.config [ "projects"; project_id places.project ]
  | Member { handle; _ } -> List.fold_left Filename.concat places.config [ "people"; handle; "projects"; project_id places.project ]
let project_folder places = List.fold_left Filename.concat places.project [ ".teaide"; "workspace" ]

let rank : Protocol.layer_scope -> int = function
  | Starter_scope -> 0
  | Org_scope -> 1
  | Team_scope _ -> 2
  | Role_scope _ -> 3
  | Project_scope -> 4
  | Person_scope -> 5
  | Person_here_scope -> 6

let discover places =
  let org = Filename.concat places.config "org" in
  let read path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
  let exposes_layer source =
    let length = String.length source in
    let rec find at =
      if at + 8 > length then None else if String.sub source at 8 = "exposing" then Some (at + 8) else find (at + 1)
    in
    let rec blank at = if at < length && String.contains " \t\r\n" source.[at] then blank (at + 1) else at in
    let rec walk at depth kept =
      if at >= length then None
      else
        match source.[at] with
        | '(' -> walk (at + 1) (depth + 1) kept
        | ')' when depth = 1 -> Some (String.of_seq (List.to_seq (List.rev kept)))
        | ')' -> walk (at + 1) (depth - 1) kept
        | char when depth = 1 -> walk (at + 1) depth (char :: kept)
        | _ -> walk (at + 1) depth kept
    in
    Option.fold ~none:false
      ~some:(fun names ->
        let names = List.map String.trim (String.split_on_char ',' names) in
        List.mem "layer" names || List.mem ".." names)
      (Option.bind (find 0) (fun after -> match blank after with start when start < length && source.[start] = '(' -> walk start 0 [] | _ -> None))
  in
  let modules folder scope =
    match Sys.readdir folder with
    | exception Sys_error _ -> []
    | names ->
        List.filter_map
          (fun file ->
            let module_name = Filename.remove_extension file in
            if Filename.extension file = ".elm" && module_name <> "" && Char.uppercase_ascii module_name.[0] = module_name.[0] then
              let path = Filename.concat folder file in
              Option.map (fun source -> { scope = scope module_name; path; module_name; source }) (read path)
            else None)
          (List.sort compare (Array.to_list names))
  in
  let scoped folder ~main scope =
    let found = modules folder (fun _ -> scope) in
    let layers, helpers = List.partition (fun found -> exposes_layer found.source) found in
    let first, rest = List.partition (fun found -> found.module_name = main) layers in
    (first @ rest, helpers)
  in
  let settled path = Result.map_error (fun (`Settings error) -> `Stack (Unsettled error)) (Settings.read path) in
  let starter =
    match read places.starter with
    | Some source -> Ok { scope = Starter_scope; path = places.starter; module_name = Filename.remove_extension (Filename.basename places.starter); source }
    | None -> Error (`Stack (Starter_unreadable { path = places.starter; report = "cannot read the file" }))
  in
  let org_layers, org_helpers = scoped org ~main:"Org" Org_scope in
  let teams = modules (Filename.concat org "teams") (fun name -> Protocol.Team_scope { name }) in
  let role =
    match places.viewer with
    | Member { layer; _ } -> layer
    | Owner ->
        Option.bind (read (Filename.concat places.config "profile.json")) (fun text ->
            match Yojson.Safe.Util.(to_string_option (member "role" (Yojson.Safe.from_string text))) with
            | Some name -> Some name
            | None | (exception Yojson.Json_error _) | (exception Yojson.Safe.Util.Type_error _) -> None)
  in
  let roles =
    Option.fold ~none:[]
      ~some:(fun name -> List.filter (fun found -> found.module_name = name) (modules (Filename.concat org "roles") (fun name -> Protocol.Role_scope { name })))
      role
  in
  let project_layers, project_helpers = scoped (project_folder places) ~main:"Project" Project_scope in
  let person_layers, person_helpers =
    let layers, helpers = scoped (folder ~config:places.config places.viewer) ~main:"Personal" Person_scope in
    let starter_module = Filename.remove_extension (Filename.basename places.starter) in
    let saved = "saved from your arrangement as code" in
    let mentions text =
      let length = String.length saved in
      let rec from at = at + length <= String.length text && (String.sub text at length = saved || from (at + 1)) in
      from 0
    in
    ( List.filter
        (fun found ->
          (not (mentions found.source))
          || String.starts_with ~prefix:(starter_module ^ "Layout") found.module_name)
        layers,
      helpers )
  in
  let here_layers, here_helpers = scoped (here places) ~main:"PersonalHere" Person_here_scope in
  let settings =
    List.fold_left
      (fun below path -> Result.bind below (fun below -> Result.map (fun top -> Settings.over ~top below) (settled path)))
      (Ok Settings.empty)
      (List.map
         (fun folder -> Filename.concat folder "settings.json")
         [ Filename.dirname places.starter; org; project_folder places; folder ~config:places.config places.viewer; here places ])
  in
  let locks =
    let path = Filename.concat org "policy.json" in
    match Option.map Yojson.Safe.from_string (read path) with
    | None -> Ok Settings.empty
    | Some (`Assoc fields) -> Result.map_error (fun (`Settings error) -> `Stack (Unsettled error)) (Settings.of_json (Option.value ~default:(`Assoc []) (List.assoc_opt "locks" fields)))
    | Some other -> Error (`Stack (Unsettled (Settings.Not_an_object (Yojson.Safe.to_string other))))
    | exception Yojson.Json_error report -> Error (`Stack (Unsettled (Settings.Unreadable { path; report })))
  in
  Result.bind starter (fun starter ->
      Result.bind settings (fun settings ->
          Result.map
            (fun locks ->
              {
                pack = places.pack;
                viewer = places.viewer;
                starter;
                layers = org_layers @ List.filter (fun found -> exposes_layer found.source) teams @ roles @ project_layers @ person_layers @ here_layers;
                helpers = org_helpers @ project_helpers @ person_helpers @ here_helpers;
                settings;
                locks;
              })
            locks))

let size (t : t) = List.length t.layers
let surface (t : t) = t.starter.module_name ^ "Workspace" ^ suffix t.viewer

let modules (t : t) k =
  let included = List.filteri (fun index _ -> index < k) t.layers in
  let quoted text =
    "\"" ^ String.concat "" (List.map (function '"' -> "\\\"" | '\\' -> "\\\\" | '\n' -> "\\n" | char -> String.make 1 char) (List.of_seq (String.to_seq text))) ^ "\""
  in
  let program =
    String.concat "\n"
      ([ Printf.sprintf "module %s exposing (main)" (surface t); ""; "import Layer"; "import " ^ t.starter.module_name ]
      @ List.map (fun layer -> "import " ^ layer.module_name) included
      @ [ ""; ""; "main ="; Printf.sprintf "    Layer.program %s.starter" t.starter.module_name ]
      @ (match included with
        | [] -> [ "        []" ]
        | first :: rest ->
            (Printf.sprintf "        [ ( %s, %s.layer )" (quoted first.path) first.module_name
            :: List.map (fun layer -> Printf.sprintf "        , ( %s, %s.layer )" (quoted layer.path) layer.module_name) rest)
            @ [ "        ]" ])
      @ [ "" ])
  in
  ((t.starter.module_name, t.starter.source)
  :: List.map
       (fun helper -> (helper.module_name, helper.source))
       (List.filter (fun helper -> List.exists (fun layer -> rank layer.scope = rank helper.scope) included) t.helpers))
  @ List.map (fun layer -> (layer.module_name, layer.source)) included
  @ [ (surface t, program) ]

let entries (t : t) k =
  List.map
    (fun layer -> { Protocol.scope = layer.scope; path = layer.path; hash = Digest.to_hex (Digest.string layer.source) })
    (t.starter :: List.filteri (fun index _ -> index < k) t.layers)

let digest (t : t) =
  Digest.string (String.concat "\000" (List.concat_map (fun layer -> [ layer.path; layer.source ]) ((t.starter :: t.layers) @ t.helpers)))

let target places (scope : Protocol.layer_scope) =
  match scope with
  | Project_scope -> Ok (Filename.concat (project_folder places) "Project.elm")
  | Person_scope -> Ok (Filename.concat (folder ~config:places.config places.viewer) "Personal.elm")
  | Person_here_scope -> Ok (Filename.concat (here places) "PersonalHere.elm")
  | Starter_scope | Org_scope | Team_scope _ | Role_scope _ -> Error (`Stack (Not_proposable scope))

let replaced (t : t) ~scope ~path ~source =
  if List.exists (fun layer -> layer.path = path) t.layers then
    { t with layers = List.map (fun layer -> if layer.path = path then { layer with source } else layer) t.layers }
  else
    let fresh = { scope; path; module_name = Filename.remove_extension (Filename.basename path); source } in
    let below, above = List.partition (fun layer -> rank layer.scope < rank scope) t.layers in
    { t with layers = below @ (fresh :: above) }

let resolve ~layers ~attempt ~last_good ~blamed =
  let open Lwt.Syntax in
  let* whole = attempt layers in
  match whole with
  | Ok running -> Lwt.return (Built running)
  | Error failure -> (
      let* kept = Option.fold ~none:(Lwt.return None) ~some:(fun build -> Lwt.map Result.to_option (build ())) last_good in
      match (kept, blamed failure) with
      | Some running, Some index when index >= 0 && index < layers -> Lwt.return (Kept_last_good { running; culprit = Layer_broke index; failure })
      | _ ->
          let rec longest k above =
            if k < 0 then Lwt.return (None, above)
            else Lwt.bind (attempt k) (function Ok running -> Lwt.return (Some (k, running), above) | Error failure -> longest (k - 1) failure)
          in
          let* found, failure = longest (layers - 1) failure in
          Lwt.return
            (match (kept, found) with
            | Some running, _ -> Kept_last_good { running; culprit = Option.fold ~none:Starter_broke ~some:(fun (k, _) -> Layer_broke k) found; failure }
            | None, Some (prefix, running) -> Fell_back { running; prefix; failure }
            | None, None -> Unbuilt failure))

let named (t : t) report =
  let header line =
    match String.split_on_char ' ' (String.trim line) with
    | "--" :: rest -> Option.map (fun file -> Filename.remove_extension file) (List.find_opt (fun word -> Filename.check_suffix word ".elm") rest)
    | _ -> None
  in
  let indexed = List.mapi (fun index (layer : layer) -> (index, layer)) t.layers in
  let index module_name =
    match List.find_opt (fun (_, (layer : layer)) -> layer.module_name = module_name) indexed with
    | Some (index, _) -> Some index
    | None ->
        Option.bind
          (List.find_opt (fun (helper : layer) -> helper.module_name = module_name) t.helpers)
          (fun (helper : layer) -> Option.map fst (List.find_opt (fun (_, (layer : layer)) -> rank layer.scope = rank helper.scope) indexed))
  in
  List.fold_left
    (fun lowest found -> Some (Option.fold ~none:found ~some:(min found) lowest))
    None
    (List.filter_map (fun line -> Option.bind (header line) index) (String.split_on_char '\n' report))

let states (t : t) (mode : Protocol.stack_mode) outcome ~report =
  let starter, layer =
    match outcome with
    | Built _ -> (On, fun _ _ -> On)
    | Kept_last_good { culprit = Starter_broke; failure; _ } -> (Kept (report failure), fun _ _ -> On)
    | Kept_last_good { culprit = Layer_broke broke; failure; _ } -> (On, fun index _ -> if index = broke then Kept (report failure) else On)
    | Fell_back { prefix; failure; _ } ->
        let blamed = Option.fold ~none:"" ~some:(fun layer -> layer.path) (List.nth_opt t.layers prefix) in
        (On, fun index _ -> if index < prefix then On else if index = prefix then Broken (report failure) else Above blamed)
    | Unbuilt failure -> (Broken (report failure), fun _ _ -> Above t.starter.path)
  in
  (t.starter, starter)
  :: List.mapi (fun index each -> (each, match mode with Safe_stack -> Safe_mode | Full_stack -> layer index each)) t.layers

let context (t : t) (mode : Protocol.stack_mode) states =
  `Assoc
    [
      ("mode", `String (match mode with Full_stack -> "full" | Safe_stack -> "safe"));
      ( "stack",
        `List
          (List.map
             (fun (layer, state) ->
               `Assoc
                 [
                   ("scope", Protocol.layer_scope_to_json layer.scope);
                   ("path", `String layer.path);
                   ( "state",
                     `Assoc
                       (match state with
                       | On -> [ ("tag", `String "on") ]
                       | Kept report -> [ ("tag", `String "kept"); ("report", `String report) ]
                       | Broken report -> [ ("tag", `String "broken"); ("report", `String report) ]
                       | Above path -> [ ("tag", `String "above"); ("path", `String path) ]
                       | Safe_mode -> [ ("tag", `String "safe") ]) );
                 ])
             states) );
      ("settings", `List (List.map (fun (key, value) -> `Assoc [ ("key", `String key); ("value", value) ]) (Settings.resolved ~locks:t.locks t.settings)));
    ]

let to_json (t : t) =
  let layer layer = `Assoc [ ("scope", Protocol.layer_scope_to_json layer.scope); ("path", `String layer.path); ("module", `String layer.module_name); ("source", `String layer.source) ] in
  `Assoc
    ([ ("pack", `String t.pack); ("starter", layer t.starter); ("layers", `List (List.map layer t.layers)); ("helpers", `List (List.map layer t.helpers)) ]
    @ match t.viewer with Owner -> [] | Member { handle; layer } -> [ ("viewer", `Assoc [ ("handle", `String handle); ("layer", Option.fold ~none:`Null ~some:(fun layer -> `String layer) layer) ]) ])

let of_json json =
  let open Yojson.Safe.Util in
  let layer json =
    match (Protocol.layer_scope_of_json (member "scope" json), member "path" json, member "module" json, member "source" json) with
    | Ok scope, `String path, `String module_name, `String source -> Some { scope; path; module_name; source }
    | _ -> None
  in
  let layers key = match member key json with `List items -> List.fold_right (fun item rest -> Option.bind rest (fun rest -> Option.map (fun layer -> layer :: rest) (layer item))) items (Some []) | _ -> None in
  match (member "pack" json, layer (member "starter" json), layers "layers", layers "helpers") with
  | `String pack, Some starter, Some layers, Some helpers ->
      let viewer =
        match member "viewer" json with
        | `Assoc _ as viewer -> ( match member "handle" viewer with `String handle -> Member { handle; layer = to_string_option (member "layer" viewer) } | _ -> Owner)
        | _ -> Owner
      in
      Some { pack; viewer; starter; layers; helpers; settings = Settings.empty; locks = Settings.empty }
  | _ -> None
  | exception Type_error _ -> None
