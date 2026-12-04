type place =
  | Panel of { view : string; dock : Protocol.dock_side }
  | Conversation of { goal : Protocol.goal_id }
  | Document
  | Presence
  | Arrangement
  | Runnable
  | Inside of Ref.t

type where = { place : place; seen_by : string list }
type entry = { ref : Ref.t; title : string; names : string list; about : string; where : where }
type action = Show | Hide | Move | Focus | Chat | Follow | Switch
type program = { module_name : string; doc : string option; tree : Yojson.Safe.t option }
type view = { id : string; title : string; drawn_by : string option }
type command = { id : string; title : string }
type integration = { name : string; title : string }
type presence = { person : string; name : string; file : string option; item : string option }
type custom = { aliases : (Ref.t * string list) list; hidden : Ref.t list; pointing : string list }
type reach = Here | Reached of string | Known of string option
type machine = { alias : string; reach : reach }

type seen = {
  views : view list;
  commands : command list;
  layouts : string list;
  packs : string list;
  programs : program list;
  integrations : integration list;
  files : string list;
  present : presence list;
  machines : machine list;
  focus : Ref.t option;
  custom : custom;
}

type t = { entries : entry list; focus : Ref.t option; named : (Protocol.goal_id * Ref.t) list; present : presence list; pointing : string list }

let no_custom = { aliases = []; hidden = []; pointing = [] }
let unseen = { views = []; commands = []; layouts = []; packs = []; programs = []; integrations = []; files = []; present = []; machines = []; focus = None; custom = no_custom }

let custom_of_json json =
  let refs what items =
    List.fold_left
      (fun found item ->
        Result.bind found (fun refs ->
            match item with
            | `String text -> Result.map (fun ref -> refs @ [ ref ]) (Result.map_error (fun (`Ref _) -> `Custom (what ^ ": not a ref: " ^ text)) (Ref.of_uri text))
            | other -> Error (`Custom (what ^ ": not a ref: " ^ Yojson.Safe.to_string other))))
      (Ok []) items
  in
  let texts what = function
    | `List items ->
        List.fold_left
          (fun found item ->
            Result.bind found (fun texts ->
                match item with `String text -> Ok (texts @ [ text ]) | other -> Error (`Custom (what ^ ": not a word: " ^ Yojson.Safe.to_string other))))
          (Ok []) items
    | `Null -> Ok []
    | other -> Error (`Custom (what ^ " is not a list: " ^ Yojson.Safe.to_string other))
  in
  match json with
  | `Assoc fields ->
      let member name = Option.value ~default:`Null (List.assoc_opt name fields) in
      Result.bind
        (match member "aliases" with
        | `Assoc named ->
            List.fold_left
              (fun found (uri, names) ->
                Result.bind found (fun aliases ->
                    Result.bind (Result.map_error (fun (`Ref _) -> `Custom ("aliases: not a ref: " ^ uri)) (Ref.of_uri uri)) (fun ref ->
                        Result.map (fun names -> aliases @ [ (ref, names) ]) (texts "aliases" names))))
              (Ok []) named
        | `Null -> Ok []
        | other -> Error (`Custom ("aliases is not an object: " ^ Yojson.Safe.to_string other)))
        (fun aliases ->
          Result.bind
            (match member "hidden" with `List items -> refs "hidden" items | `Null -> Ok [] | other -> Error (`Custom ("hidden is not a list: " ^ Yojson.Safe.to_string other)))
            (fun hidden -> Result.map (fun pointing -> { aliases; hidden; pointing = List.map Sessions.Words.lowered pointing }) (texts "pointing" (member "pointing"))))
  | `Null -> Ok no_custom
  | other -> Error (`Custom ("not an object: " ^ Yojson.Safe.to_string other))

let views_by_hand : (string * string list * Protocol.dock_side) list =
  [
    ("explorer", [ "explorer"; "files"; "file tree"; "проводник"; "файлы" ], Code_dock);
    ("search", [ "search"; "find in files"; "поиск" ], Code_dock);
    ("scm", [ "source control"; "scm"; "git"; "changes"; "контроль версий"; "гит" ], Code_dock);
    ("branches", [ "branches"; "branch"; "git branches"; "ветки"; "бранчи" ], Code_dock);
    ("outline", [ "outline"; "symbols"; "структура" ], Code_dock);
    ("debug", [ "debugger"; "debug"; "run and debug"; "отладка"; "отладчик" ], Code_dock);
    ("tests", [ "tests"; "test explorer"; "тесты" ], Code_dock);
    ("widgets", [ "widgets"; "widget list"; "виджеты" ], Code_dock);
    ("integrations", [ "integrations"; "интеграции" ], Code_dock);
    ("settings", [ "settings"; "настройки" ], Code_dock);
    ("problems", [ "problems"; "errors"; "diagnostics"; "проблемы"; "ошибки" ], Bottom_dock);
    ("terminal", [ "terminal"; "shell"; "терминал"; "консоль" ], Bottom_dock);
    ("terminals", [ "terminals"; "processes"; "терминалы"; "процессы" ], Bottom_dock);
    ("test-runs", [ "test runs"; "test results"; "latest tests"; "результаты тестов" ], Bottom_dock);
    ("output", [ "output"; "вывод" ], Bottom_dock);
    ("timeline", [ "timeline"; "history"; "история" ], Bottom_dock);
    ("threads", [ "threads"; "ask threads"; "треды" ], Bottom_dock);
    ("workspace", [ "workspace layers"; "layers"; "слои" ], Bottom_dock);
    ("evidence", [ "evidence"; "agent evidence" ], Right_dock);
    ("room", [ "review room"; "room"; "комната ревью"; "комнату ревью"; "комната"; "комнату" ], Right_dock);
    ("agent", [ "stage"; "agents conversation"; "сцена"; "сцену" ], Right_dock);
  ]

let of_live events (seen : seen) =
  let bodies = List.map (fun (event : Protocol.event) -> event.body) events in
  let people =
    List.fold_left
      (fun known (body : Protocol.body) ->
        let noted id name = match List.mem_assoc id known with true -> known | false -> known @ [ (id, name) ] in
        match body with
        | Person_invited { person = Person_id id; name; _ } -> noted id name
        | Member_joined { person; name; _ } | Member_signed_in { person; name; _ } | Goal_asked { by = person; name; _ } -> noted person name
        | _ -> known)
      (List.map (fun (presence : presence) -> (presence.person, presence.name)) seen.present)
      bodies
  in
  let short text =
    let line = List.hd (String.split_on_char '\n' (String.trim text)) in
    let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' line) in
    String.concat " " (List.filteri (fun at _ -> at < 6) words) ^ match List.length words > 6 with true -> "…" | false -> ""
  in
  let joined parts = String.concat " · " (List.filter (fun part -> part <> "") parts) in
  let program name = List.find_opt (fun (program : program) -> program.module_name = name) seen.programs in
  let drawn name = Option.map Drawn.read (Option.bind (program name) (fun (program : program) -> program.tree)) in
  let told name =
    let shown = drawn name and doc = Option.bind (program name) (fun (program : program) -> program.doc) in
    ( Names.of_module name
      :: List.filter_map Fun.id [ Option.bind shown (fun (shown : Drawn.t) -> shown.title); Option.bind doc Names.of_doc ],
      Option.fold ~none:"" ~some:(fun (shown : Drawn.t) -> joined (Option.to_list shown.title @ shown.figures @ shown.labels)) shown )
  in
  let arranging =
    List.filter_map (function Protocol.Goal_routed { goal; target = Workspace { surface = Arrangement; _ }; _ } -> Some goal | _ -> None) bodies
  in
  let ended goal = List.exists (function Protocol.Goal_ended { goal = over; _ } -> over = goal | _ -> false) bodies in
  let latest_of agent =
    List.fold_left
      (fun said (body : Protocol.body) ->
        match body with
        | Agent_step { agent = stepped; description; _ } when stepped = agent -> description
        | Agent_finished { agent = done_; summary } when done_ = agent -> "finished: " ^ summary
        | Agent_failed { agent = failed; reason } when failed = agent -> "failed: " ^ reason
        | Agent_stopped { agent = stopped; _ } when stopped = agent -> "stopped"
        | _ -> said)
      "" bodies
  in
  let standing diff =
    List.fold_left
      (fun said (body : Protocol.body) ->
        match body with
        | Diff_accepted { diff = ruled } when ruled = diff -> "accepted"
        | Diff_returned { diff = ruled; _ } when ruled = diff -> "returned"
        | Diff_rejected { diff = ruled } when ruled = diff -> "rejected"
        | Diff_merged { diff = ruled; _ } when ruled = diff -> "merged"
        | _ -> said)
      "waiting for review" bodies
  in
  let resolved (Protocol.Comment_id id) = List.exists (function Protocol.Thread_resolved { thread = Comment_id thread; _ } -> thread = id | _ -> false) bodies in
  let present_on path = List.filter_map (fun (presence : presence) -> Option.bind presence.file (fun file -> if file = path then Some presence.name else None)) seen.present in
  let drafted kind id ~title ~own ~derived ~about place = Option.map (fun ref -> (ref, title, own, derived, about, place)) (Ref.make kind id) in
  let views =
    List.filter_map
      (fun id ->
        let hand = List.find_opt (fun (known, _, _) -> known = id) views_by_hand in
        let desktop = List.find_opt (fun (view : view) -> view.id = id) seen.views in
        let derived, about = Option.fold ~none:([], "") ~some:told (Option.bind desktop (fun (view : view) -> view.drawn_by)) in
        drafted View id
          ~title:
            (Option.fold
               ~none:(Option.fold ~none:id ~some:(fun (_, names, _) -> String.capitalize_ascii (List.hd names)) hand)
               ~some:(fun (view : view) -> view.title)
               desktop)
          ~own:(Option.fold ~none:[] ~some:(fun (_, names, _) -> names) hand)
          ~derived:(Option.fold ~none:[] ~some:(fun (view : view) -> [ view.title ]) desktop @ [ Names.of_module id ] @ derived)
          ~about:(joined [ Option.fold ~none:"" ~some:(fun (view : view) -> view.title) desktop; about ])
          (Panel { view = id; dock = Option.fold ~none:Protocol.Right_dock ~some:(fun (_, _, dock) -> dock) hand }))
      (List.sort_uniq compare
         (List.map (fun (id, _, _) -> id) views_by_hand
         @ List.filter_map (fun (view : view) -> match String.starts_with ~prefix:"widget:" view.id with true -> None | false -> Some view.id) seen.views))
  in
  let widgets =
    let packed name = List.exists (function Protocol.Pack_installed { widget = Widget_id packed; _ } -> packed = name | _ -> false) bodies in
    List.filter_map
      (fun name ->
        let derived, about = told name in
        let installed = List.filter_map (function Protocol.Widget_installed { widget = Widget_id named; title; _ } when named = name -> Some title | _ -> None) bodies in
        drafted Widget name
          ~title:(Option.value ~default:(String.capitalize_ascii (Names.of_module name)) (Option.bind (drawn name) (fun (shown : Drawn.t) -> shown.title)))
          ~own:[] ~derived:((Sessions.Words.lowered name :: derived) @ installed)
          ~about:(joined [ "widget " ^ name; about ])
          (Panel { view = "widget:" ^ name; dock = Right_dock }))
      (List.sort_uniq compare (List.filter_map (function Protocol.Widget_live { widget = Widget_id name; _ } when not (packed name) -> Some name | _ -> None) bodies))
  in
  let layouts =
    List.filter_map
      (fun name -> drafted Layout name ~title:name ~own:[] ~derived:[ name ] ~about:("the layout " ^ name) Arrangement)
      (List.sort_uniq compare seen.layouts)
  in
  let packs =
    List.filter_map
      (fun pack ->
        drafted Pack pack
          ~title:(String.capitalize_ascii (Names.of_module pack))
          ~own:(Option.value ~default:[] (List.assoc_opt pack [ ("classic-ide", [ "classic ide"; "classic" ]); ("tiled", [ "tiling wm"; "tiling"; "tiled" ]); ("tiles", [ "live tiles"; "tiles" ]) ]))
          ~derived:[ Names.of_module pack ] ~about:("the workspace pack " ^ pack) Arrangement)
      (List.sort_uniq compare seen.packs)
  in
  let layers =
    let stack = List.fold_left (fun found (body : Protocol.body) -> match body with Workspace_built { stack; _ } -> stack | _ -> found) [] bodies in
    List.filter_map
      (fun (layer : Protocol.layer_entry) ->
        let name = Filename.remove_extension (Filename.basename layer.path) in
        let scope =
          match layer.scope with
          | Starter_scope -> "starter"
          | Org_scope -> "organization"
          | Team_scope { name } -> "team " ^ name
          | Role_scope { name } -> "role " ^ name
          | Project_scope -> "project"
          | Person_scope -> "person"
          | Person_here_scope -> "person here"
        in
        drafted Layer layer.path ~title:name ~own:[] ~derived:[ Names.of_module name; scope ^ " layer" ] ~about:(joined [ "the " ^ scope ^ " layer"; layer.path ])
          (Panel { view = "workspace"; dock = Bottom_dock }))
      stack
  in
  let sessions =
    List.filter_map
      (function
        | Protocol.Goal_created { goal = Goal_id id as goal; text } when not (List.mem goal arranging) ->
            drafted Session id ~title:(short text) ~own:[] ~derived:[ short text; id ]
              ~about:(joined [ text; (match ended goal with true -> "ended" | false -> "running") ])
              (Conversation { goal })
        | _ -> None)
      bodies
  in
  let agents =
    List.filter_map
      (function
        | Protocol.Agent_spawned { agent = Agent_id id as agent; goal; task; title; _ } when not (List.mem goal arranging) ->
            let named = Option.value ~default:(short task) title in
            drafted Agent id ~title:named ~own:[] ~derived:[ named; id ] ~about:(joined [ task; latest_of agent ]) (Conversation { goal })
        | _ -> None)
      bodies
  in
  let persons =
    List.filter_map
      (fun (id, name) ->
        let here = List.find_opt (fun (presence : presence) -> presence.person = id) seen.present in
        drafted Person id ~title:name ~own:[] ~derived:(name :: Option.to_list (List.nth_opt (String.split_on_char ' ' name) 0))
          ~about:
            (Option.fold ~none:(name ^ ", not here now")
               ~some:(fun (presence : presence) -> joined [ name ^ " is here"; Option.fold ~none:"" ~some:(fun file -> "has " ^ file ^ " open") presence.file ])
               here)
          Presence)
      people
  in
  let diffs, evidence =
    List.split
      (List.filter_map
         (function
           | Protocol.Diff_staged { diff = Diff_id id as diff; author; claim; hunks; _ } ->
               let files = String.concat ", " (List.sort_uniq compare (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks)) in
               Some
                 ( drafted Diff id ~title:(short claim) ~own:[] ~derived:[ short claim; id ] ~about:(joined [ claim; files; standing diff ]) Document,
                   match author with
                   | By_agent _ ->
                       drafted Evidence id ~title:("Evidence for " ^ short claim) ~own:[] ~derived:[ "evidence " ^ id; "evidence for " ^ short claim ]
                         ~about:(joined [ "the evidence card of " ^ claim; files; standing diff ])
                         (Panel { view = "room"; dock = Right_dock })
                   | By_person -> None )
           | _ -> None)
         bodies)
  in
  let comments =
    List.filter_map
      (fun (body : Protocol.body) ->
        match body with
        | Comment_added { comment = Comment_id id as comment; target; author = Person_id author; text; thread = None } ->
            let on = match target with In_file { path; _ } -> path | On_widget { widget = Widget_id widget } -> "the widget " ^ widget | On_node { node } -> node in
            drafted Comment id ~title:(short text) ~own:[] ~derived:[ short text ]
              ~about:(joined [ Option.value ~default:author (List.assoc_opt author people) ^ " on " ^ on ^ ": " ^ text; (match resolved comment with true -> "resolved" | false -> "open") ])
              (match target with
              | In_file { path; _ } -> Option.fold ~none:Document ~some:(fun file -> Inside file) (Ref.make File path)
              | On_widget { widget = Widget_id widget } -> Option.fold ~none:Document ~some:(fun shown -> Inside shown) (Ref.make Widget widget)
              | On_node _ -> Document)
        | _ -> None)
      bodies
  in
  let files =
    let touched =
      List.concat_map
        (function
          | Protocol.Agent_touched { changed; _ } -> changed
          | Diff_staged { hunks; _ } -> List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks
          | Comment_added { target = In_file { path; _ }; _ } -> [ path ]
          | _ -> [])
        bodies
    in
    let focused = Option.fold ~none:[] ~some:(fun (ref : Ref.t) -> match ref.kind with File -> [ ref.id ] | _ -> []) seen.focus in
    List.filter_map
      (fun path ->
        let base = Filename.basename path in
        let notes = List.length (List.filter (function Protocol.Comment_added { target = In_file { path = on; _ }; _ } -> on = path | _ -> false) bodies) in
        drafted File path ~title:path ~own:[] ~derived:[ path; base; Filename.remove_extension base ]
          ~about:
            (joined
               [
                 path;
                 (match List.mem path seen.files with true -> "changed in the working tree" | false -> "");
                 (match notes with 0 -> "" | 1 -> "1 comment" | n -> string_of_int n ^ " comments");
                 (match present_on path with [] -> "" | names -> "open for " ^ String.concat ", " names);
               ])
          Document)
      (List.sort_uniq compare (seen.files @ touched @ focused @ List.filter_map (fun (presence : presence) -> presence.file) seen.present))
  in
  let integrations =
    List.filter_map
      (fun (integration : integration) ->
        drafted Integration integration.name ~title:integration.title ~own:[] ~derived:[ integration.title; Names.of_module integration.name ]
          ~about:("the integration " ^ integration.title)
          (Panel { view = "integrations"; dock = Code_dock }))
      (List.sort_uniq compare seen.integrations)
  in
  let settings =
    List.filter_map
      (fun (id, own, about) -> drafted Setting id ~title:(String.capitalize_ascii (List.hd own)) ~own ~derived:[] ~about (Panel { view = "settings"; dock = Code_dock }))
      [
        ("model", [ "model"; "модель"; "модели" ], "which model the agents use");
        ("budget", [ "budget"; "бюджет" ], "how many tokens a goal may spend");
        ("autonomy", [ "autonomy"; "автономия" ], "what runs without asking");
        ("place", [ "where work lands" ], "whether work lands for the person or the team");
      ]
  in
  let commands =
    List.filter_map (fun (command : command) -> drafted Command command.id ~title:command.title ~own:[] ~derived:[ command.title ] ~about:command.title Runnable) seen.commands
  in
  let machines =
    List.filter_map
      (fun (machine : machine) ->
        match machine.reach with
        | Here ->
            drafted Machine "local" ~title:("This machine (" ^ machine.alias ^ ")")
              ~own:[ "this machine"; "this computer"; "local machine"; "эта машина"; "этот компьютер"; "локальная машина" ]
              ~derived:[ machine.alias; "local" ] ~about:("this machine, " ^ machine.alias) Document
        | Reached about ->
            drafted Machine machine.alias ~title:machine.alias ~own:[] ~derived:[ machine.alias; machine.alias ^ " machine" ]
              ~about:(joined [ "the machine " ^ machine.alias; about ]) Document
        | Known host ->
            drafted Machine machine.alias ~title:machine.alias ~own:[]
              ~derived:([ machine.alias; machine.alias ^ " machine" ] @ Option.to_list host)
              ~about:(joined [ "the machine " ^ machine.alias; "not connected"; Option.value ~default:"" host ]) Document)
      seen.machines
  in
  let pointing = [ "this"; "that"; "here"; "it"; "это"; "то"; "его"; "её"; "ее"; "сюда"; "эту"; "этот" ] @ seen.custom.pointing in
  let drafts =
    views @ widgets @ layouts @ packs @ layers @ sessions @ agents @ persons @ List.filter_map Fun.id diffs @ List.filter_map Fun.id evidence @ comments @ files
    @ integrations @ settings @ commands @ machines
    |> List.filter (fun (ref, _, _, _, _, _) -> not (List.mem ref seen.custom.hidden))
    |> List.fold_left (fun kept ((ref, _, _, _, _, _) as draft) -> match List.exists (fun (other, _, _, _, _, _) -> other = ref) kept with true -> kept | false -> draft :: kept) []
    |> List.rev
    |> List.map (fun (ref, title, own, derived, about, place) ->
           (ref, title, own @ List.concat_map snd (List.filter (fun (aliased, _) -> aliased = ref) seen.custom.aliases), derived, about, place))
  in
  let owned = List.concat_map (fun (ref, _, own, _, _, _) -> List.map (fun name -> (Names.key name, ref)) own) drafts in
  let entries =
    List.map
      (fun (ref, title, own, derived, about, place) ->
        let kept = List.filter (fun name -> List.for_all (fun (key, owner) -> key <> Names.key name || owner = ref) owned) derived in
        let names =
          List.rev
            (snd
               (List.fold_left
                  (fun (keys, names) name ->
                    let key = Names.key name in
                    match key = "" || List.mem key keys || List.mem key pointing with true -> (keys, names) | false -> (key :: keys, name :: names))
                  ([], []) (own @ kept)))
        in
        {
          ref;
          title;
          names;
          about;
          where =
            {
              place;
              seen_by =
                (match ref.kind with
                | File -> present_on ref.id
                | _ -> List.filter_map (fun (presence : presence) -> Option.bind presence.item (fun item -> match item = Ref.to_uri ref with true -> Some presence.name | false -> None)) seen.present);
            };
        })
      drafts
  in
  let named =
    List.fold_left
      (fun named (body : Protocol.body) ->
        match body with
        | Goal_arranged { goal; ops; _ } ->
            List.fold_left
              (fun named (op : Protocol.arrangement_op) ->
                Option.fold ~none:named
                  ~some:(fun ref -> (goal, ref) :: named)
                  (match op with
                  | Open_object { ref } -> Result.to_option (Ref.of_uri ref)
                  | Place_view { view; _ } -> (
                      match String.starts_with ~prefix:"widget:" view with
                      | true -> Ref.make Widget (String.sub view 7 (String.length view - 7))
                      | false -> Ref.make View view)
                  | Show_dock _ | Hide_dock _ | Switch_layout _ | Save_layout _ | Delete_layout _ | List_layouts | Switch_workspace _ -> None))
              named ops
        | _ -> named)
      [] bodies
  in
  { entries; focus = seen.focus; named; present = seen.present; pointing }

let entries t = t.entries

let find t (ref : Ref.t) =
  Option.fold
    ~none:(match ref.kind with File -> Some { ref; title = ref.id; names = [ ref.id ]; about = ref.id; where = { place = Document; seen_by = [] } } | _ -> None)
    ~some:Option.some
    (List.find_opt (fun entry -> entry.ref = ref) t.entries)

let focus t = t.focus

let named t ~within =
  let ours, others = List.partition (fun (goal, _) -> Some goal = within) t.named in
  List.map snd (ours @ others)

let present t = t.present
let pointing t = t.pointing

let can entry =
  match entry.where.place with
  | Panel _ -> [ Show; Hide; Move; Focus ]
  | Conversation _ -> [ Show; Focus; Chat ]
  | Document -> [ Show; Focus ]
  | Presence -> [ Show; Focus; Follow ]
  | Arrangement -> [ Show; Switch ]
  | Runnable -> [ Show ]
  | Inside _ -> [ Show; Focus ]
