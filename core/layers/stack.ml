open Jsonkit.Primitives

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

(** What every program of a stack is told. *)
module Told = struct
  type state =
    | On [@name "on"]
    | Kept of { report : string } [@name "kept"]
    | Broken of { report : string } [@name "broken"]
    | Above of { path : string } [@name "above"]
    | Safe [@name "safe"]
  [@@deriving to_json] [@@compact_variants]

  type layer = { scope : Protocol.layer_scope; path : string; state : state } [@@deriving to_json]
  type setting = { key : string; value : Derived.Foreign.t } [@@deriving to_json]
  type t = { mode : Protocol.stack_mode; stack : layer list; settings : setting list } [@@deriving to_json]
end

(** The last good stack as its file keeps it. *)
module File = struct
  type layer = { scope : Protocol.layer_scope; path : string; module_name : string; [@key "module"] source : string } [@@deriving json]
  type viewer = { handle : string; layer : string option [@option] } [@@deriving json]
  type t = { pack : string; starter : layer; layers : layer list; helpers : layer list; viewer : viewer option [@option] [@drop_default] } [@@deriving json]
end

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

module Read = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type profile = { role : string option [@option] } [@@deriving of_json]

  module Locks = struct
    type t = Absent | Given of Derived.Foreign.t

    let of_json json = Given (Derived.Foreign.of_json json)
  end

  type policy = { locks : Locks.t [@default Locks.Absent] } [@@deriving of_json]
end

let discover places =
  let org = Filename.concat places.config "org" in
  let read path = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
  let exposes_layer source =
    Result.fold
      ~ok:(fun (header : Elm_source.Header.t) ->
        match Elm_source.Exposing.exposes header.exposing (Elm_source.Lower.known "layer") with `Exposed -> true | `Hidden -> false)
      ~error:(fun (`Header _) -> false)
      (Elm_source.Header.read source)
  in
  let modules folder scope =
    match Sys.readdir folder with
    | exception Sys_error _ -> []
    | names ->
        List.filter_map
          (fun file ->
            match (Filename.check_suffix file ".elm", Elm_source.Module_name.of_string (Filename.remove_extension file)) with
            | true, Ok named ->
                let module_name = Elm_source.Module_name.to_string named and path = Filename.concat folder file in
                Option.map (fun source -> { scope = scope module_name; path; module_name; source }) (read path)
            | (true | false), (Ok _ | Error (`Module_name _)) -> None)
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
            match Derived.parsed Read.profile_of_json text with Ok { role } -> role | Error _ -> None)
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
    | Some json -> (
        match Derived.read Read.policy_of_json json with
        | Ok { locks = Absent } -> Ok Settings.empty
        | Ok { locks = Given locks } ->
            Result.map_error (fun (`Settings error) -> `Stack (Unsettled error)) (Settings.of_json (Derived.Foreign.given locks))
        | Error _ -> Error (`Stack (Unsettled (Settings.Not_an_object (Yojson.Safe.to_string json)))))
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

let built_in places ~source =
  {
    pack = places.pack;
    viewer = places.viewer;
    starter = { scope = Starter_scope; path = places.starter; module_name = Filename.remove_extension (Filename.basename places.starter); source };
    layers = [];
    helpers = [];
    settings = Settings.empty;
    locks = Settings.empty;
  }

let size (t : t) = List.length t.layers
let surface (t : t) = t.starter.module_name ^ "Workspace" ^ suffix t.viewer

let modules (t : t) k =
  let included = List.filteri (fun index _ -> index < k) t.layers in
  let program =
    let open Elm_source in
    let named text = Result.to_option (Module_name.of_string text) in
    Option.bind (named (surface t)) (fun surface ->
        Option.map
          (fun starter ->
            let layers = List.filter_map (fun layer -> Option.map (fun name -> (layer, name)) (named layer.module_name)) included in
            ( Module_name.to_string surface,
              File.print
                {
                  name = surface;
                  exposing = Only (Build.exposed_value "main", []);
                  doc = None;
                  imports = List.map (fun name -> { Import.name; alias = None; exposing = None }) (Module_name.known "Layer" :: starter :: List.map snd layers);
                  declarations =
                    [
                      Value
                        {
                          doc = None;
                          annotation = None;
                          name = Lower.known "main";
                          arguments = [];
                          body =
                            Build.apply (Build.value "Layer" "program")
                              [
                                Expr.Value (starter, Lower.known "starter");
                                List (List.map (fun (layer, name) -> Expr.Tuple (String layer.path, Value (name, Lower.known "layer"), None)) layers);
                              ];
                        };
                    ];
                } ))
          (named t.starter.module_name))
  in
  ((t.starter.module_name, t.starter.source)
  :: List.map
       (fun helper -> (helper.module_name, helper.source))
       (List.filter (fun helper -> List.exists (fun layer -> rank layer.scope = rank helper.scope) included) t.helpers))
  @ List.map (fun layer -> (layer.module_name, layer.source)) included
  @ Option.to_list program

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

let context (t : t) mode states =
  let stack =
    List.map
      (fun ((layer : layer), (state : state)) ->
        {
          Told.scope = layer.scope;
          path = layer.path;
          state = (match state with On -> On | Kept report -> Kept { report } | Broken report -> Broken { report } | Above path -> Above { path } | Safe_mode -> Safe);
        })
      states
  in
  let settings = List.map (fun (key, value) -> { Told.key; value = Derived.Foreign.taken value }) (Settings.resolved ~locks:t.locks t.settings) in
  (Told.to_json { mode; stack; settings } :> Yojson.Safe.t)

let to_json (t : t) =
  let kept (layer : layer) = { File.scope = layer.scope; path = layer.path; module_name = layer.module_name; source = layer.source } in
  let viewer = match t.viewer with Owner -> None | Member { handle; layer } -> Some { File.handle; layer } in
  (File.to_json { pack = t.pack; starter = kept t.starter; layers = List.map kept t.layers; helpers = List.map kept t.helpers; viewer } :> Yojson.Safe.t)

let of_json json =
  let layer (kept : File.layer) = { scope = kept.scope; path = kept.path; module_name = kept.module_name; source = kept.source } in
  Result.map
    (fun { File.pack; starter; layers; helpers; viewer } ->
      {
        pack;
        viewer = Option.fold ~none:Owner ~some:(fun { File.handle; layer } -> Member { handle; layer }) viewer;
        starter = layer starter;
        layers = List.map layer layers;
        helpers = List.map layer helpers;
        settings = Settings.empty;
        locks = Settings.empty;
      })
    (Derived.read File.of_json json)
