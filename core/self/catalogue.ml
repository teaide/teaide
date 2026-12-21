type place =
  | Panel of { view : string; dock : Protocol.dock_side }
  | Conversation of { goal : Protocol.goal_id }
  | Document
  | Presence
  | Arrangement
  | Runnable
  | Inside of Ref.t

type state = Open of string | Closed
type where = { place : place; state : state; seen_by : string list }
type action = Show | Hide | Move | Focus | Chat | Follow | Switch
type can = { acts : action list; messages : string list; commands : string list }
type entry = { ref : Ref.t; title : string; names : string list; about : string; can : can; where : where }
type program = { module_name : string; doc : string option; accepts : string list; tree : Yojson.Safe.t option }
type view = { id : string; title : string; drawn_by : string option }
type command = { id : string; title : string; takes : Ref.t option }
type run = Runs | Ended of int option
type terminal = { id : string; title : string; command : string option; cwd : string; run : run }
type seeing = Every_kind | Only_kinds of Ref.kind list
type arranged = { layout : string option; placed : (string * string) list }
type integration = { name : string; title : string }
type presence = { person : string; name : string; file : string option; item : string option }
type custom = { aliases : (Ref.t * string list) list; hidden : Ref.t list; pointing : string list; agents : seeing }
type reach = Here | Reached of string | Known
type machine = { alias : string; reach : reach }

(** An entry before its names are settled: the names it owns and those derived, which yield to another's own. *)
type draft = { ref : Ref.t; title : string; own : string list; derived : string list; about : string; place : place; state : state; messages : string list }
type holding = Listed | Installed of { version : string; newer : string option }
type store_app = { name : string; title : string; summary : string; holding : holding }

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
  terminals : terminal list;
  store_apps : store_app list;
  focus : Ref.t option;
  arranged : arranged;
  today : float;
  custom : custom;
}

type t = {
  entries : entry list;
  focus : Ref.t option;
  named : (Protocol.goal_id * Ref.t) list;
  present : presence list;
  pointing : string list;
  agents : seeing;
  admits : Ref.t -> bool;  (** Whether a ref outside the entries, a file, may still be found. *)
}

let no_custom = { aliases = []; hidden = []; pointing = []; agents = Every_kind }

let unseen =
  {
    views = [];
    commands = [];
    layouts = [];
    packs = [];
    programs = [];
    integrations = [];
    files = [];
    present = [];
    machines = [];
    terminals = [];
    store_apps = [];
    focus = None;
    arranged = { layout = None; placed = [] };
    today = 0.;
    custom = no_custom;
  }

module Custom_wire = struct
  open Jsonkit.Primitives

  type t = {
    aliases : Derived.Foreign.t option; [@option]
    hidden : Derived.Foreign.t option; [@option]
    pointing : Derived.Foreign.t option; [@option]
    agents : Derived.Foreign.t option; [@option]
  }
  [@@deriving of_json]
end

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
  match Derived.read Custom_wire.of_json json with
  | Ok fields ->
      let value raw = Option.fold ~none:`Null ~some:Derived.Foreign.given raw in
      Result.bind
        (let aliases = value fields.aliases in
         match (aliases, Derived.Object.fields aliases) with
         | _, Some named ->
            List.fold_left
              (fun found (uri, names) ->
                Result.bind found (fun aliases ->
                    Result.bind (Result.map_error (fun (`Ref _) -> `Custom ("aliases: not a ref: " ^ uri)) (Ref.of_uri uri)) (fun ref ->
                        Result.map (fun names -> aliases @ [ (ref, names) ]) (texts "aliases" names))))
              (Ok []) named
         | `Null, None -> Ok []
         | other, None -> Error (`Custom ("aliases is not an object: " ^ Yojson.Safe.to_string other)))
        (fun aliases ->
          Result.bind
            (match value fields.hidden with `List items -> refs "hidden" items | `Null -> Ok [] | other -> Error (`Custom ("hidden is not a list: " ^ Yojson.Safe.to_string other)))
            (fun hidden ->
              Result.bind (texts "pointing" (value fields.pointing)) (fun pointing ->
                  Result.map
                    (fun agents -> { aliases; hidden; pointing = List.map Sessions.Words.lowered pointing; agents })
                    (match value fields.agents with
                    | `Null -> Ok Every_kind
                    | named ->
                        Result.bind (texts "agents" named) (fun words ->
                            Result.map
                              (fun kinds -> Only_kinds kinds)
                              (List.fold_left
                                 (fun found word ->
                                   Result.bind found (fun kinds ->
                                       Option.fold ~none:(Error (`Custom ("agents: not a kind: " ^ word))) ~some:(fun kind -> Ok (kinds @ [ kind ])) (Ref.kind_of_word word)))
                                 (Ok []) words))))))
  | Error _ when json = `Null -> Ok no_custom
  | Error _ -> Error (`Custom ("not an object: " ^ Yojson.Safe.to_string json))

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
  let accepted name = Option.fold ~none:[] ~some:(fun (program : program) -> program.accepts) (program name) in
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
        | Agent_step { agent = stepped; description; _ } when stepped = agent -> `Working description
        | Agent_finished { agent = done_; summary } when done_ = agent -> `Over ("finished: " ^ summary)
        | Agent_failed { agent = failed; reason; _ } when failed = agent -> `Over ("failed: " ^ reason)
        | Agent_stopped { agent = stopped; _ } when stopped = agent -> `Over "stopped"
        | _ -> said)
      (`Working "") bodies
  in
  let standing diff =
    List.fold_left
      (fun said (body : Protocol.body) ->
        match body with
        | Diff_accepted { diff = ruled } when ruled = diff -> `Ruled "accepted"
        | Diff_returned { diff = ruled; _ } when ruled = diff -> `Ruled "returned"
        | Diff_rejected { diff = ruled } when ruled = diff -> `Ruled "rejected"
        | Diff_merged { diff = ruled; _ } when ruled = diff -> `Ruled "merged"
        | _ -> said)
      `Waiting bodies
  in
  let standing_text diff = match standing diff with `Waiting -> "waiting for review" | `Ruled said -> said in
  let resolved (Protocol.Comment_id id) = List.exists (function Protocol.Thread_resolved { thread = Comment_id thread; _ } -> thread = id | _ -> false) bodies in
  let present_on path = List.filter_map (fun (presence : presence) -> Option.bind presence.file (fun file -> if file = path then Some presence.name else None)) seen.present in
  let drafted kind id ~title ~own ~derived ~about ~state place =
    Option.map (fun ref -> { ref; title; own; derived; about; place; state; messages = [] }) (Ref.make kind id)
  in
  let arranged view = Option.fold ~none:Closed ~some:(fun where -> Open where) (List.assoc_opt view seen.arranged.placed) in
  let views =
    List.filter_map
      (fun id ->
        let hand = List.find_opt (fun (known, _, _) -> known = id) views_by_hand in
        let desktop = List.find_opt (fun (view : view) -> view.id = id) seen.views in
        let drawer = Option.bind desktop (fun (view : view) -> view.drawn_by) in
        let derived, about = Option.fold ~none:([], "") ~some:told drawer in
        Option.map
          (fun (draft : draft) -> { draft with messages = Option.fold ~none:[] ~some:accepted drawer })
          (drafted View id
             ~title:
               (Option.fold
                  ~none:(Option.fold ~none:id ~some:(fun (_, names, _) -> String.capitalize_ascii (List.hd names)) hand)
                  ~some:(fun (view : view) -> view.title)
                  desktop)
             ~own:(Option.fold ~none:[] ~some:(fun (_, names, _) -> names) hand)
             ~derived:(Option.fold ~none:[] ~some:(fun (view : view) -> [ view.title ]) desktop @ [ Names.of_module id ] @ derived)
             ~about:(joined [ Option.fold ~none:"" ~some:(fun (view : view) -> view.title) desktop; about ])
             ~state:(arranged id)
             (Panel { view = id; dock = Option.fold ~none:Protocol.Right_dock ~some:(fun (_, _, dock) -> dock) hand })))
      (List.sort_uniq compare
         (List.map (fun (id, _, _) -> id) views_by_hand
         @ List.filter_map (fun (view : view) -> match String.starts_with ~prefix:"widget:" view.id with true -> None | false -> Some view.id) seen.views))
  in
  let widgets =
    let packed = Hashtbl.create 16 and titled = Hashtbl.create 64 and live = Hashtbl.create 64 in
    let titles name = Option.value ~default:[] (Hashtbl.find_opt titled name) in
    List.iter
      (function
        | Protocol.Pack_installed { widget = Widget_id name; _ } -> Hashtbl.replace packed name ()
        | Widget_live { widget = Widget_id name; _ } -> Hashtbl.replace live name ()
        | Widget_installed { widget = Widget_id name; title; _ } when not (List.mem title (titles name)) -> Hashtbl.replace titled name (titles name @ [ title ])
        | _ -> ())
      bodies;
    List.filter_map
      (fun name ->
        let derived, about = told name in
        Option.map
          (fun (draft : draft) -> { draft with messages = accepted name })
          (drafted Widget name
             ~title:(Option.value ~default:(String.capitalize_ascii (Names.of_module name)) (Option.bind (drawn name) (fun (shown : Drawn.t) -> shown.title)))
             ~own:[] ~derived:((Sessions.Words.lowered name :: derived) @ titles name)
             ~about:(joined [ "widget " ^ name; about ])
             ~state:(arranged ("widget:" ^ name))
             (Panel { view = "widget:" ^ name; dock = Right_dock })))
      (List.filter (fun name -> not (Hashtbl.mem packed name)) (List.sort compare (List.of_seq (Hashtbl.to_seq_keys live))))
  in
  let layouts =
    List.filter_map
      (fun name ->
        drafted Layout name ~title:name ~own:[] ~derived:[ name ] ~about:("the layout " ^ name)
          ~state:(match seen.arranged.layout with Some shown when shown = name -> Open "shown now" | Some _ | None -> Closed)
          Arrangement)
      (List.sort_uniq compare seen.layouts)
  in
  let packs =
    List.filter_map
      (fun pack ->
        drafted Pack pack
          ~title:(String.capitalize_ascii (Names.of_module pack))
          ~own:(Option.value ~default:[] (List.assoc_opt pack [ ("home", [ "home screen"; "home" ]) ]))
          ~derived:[ Names.of_module pack ] ~about:("the workspace pack " ^ pack) ~state:Closed Arrangement)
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
          ~state:(Open "applied to the workspace") (Panel { view = "workspace"; dock = Bottom_dock }))
      stack
  in
  let goals = List.filter_map (function Protocol.Goal_created { goal; text } when not (List.mem goal arranging) -> Some (goal, text) | _ -> None) bodies in
  let sessions =
    List.filter_map
      (fun ((Protocol.Goal_id id as goal), text) ->
        drafted Session id ~title:(short text) ~own:[] ~derived:[ short text; id ]
          ~about:(joined [ text; (match ended goal with true -> "ended" | false -> "running") ])
          ~state:(match ended goal with true -> Closed | false -> Open "running")
          (Conversation { goal }))
      goals
  in
  let spawned = List.filter_map (function Protocol.Agent_spawned { agent; goal; task; title; _ } -> Some (agent, goal, task, title) | _ -> None) bodies in
  let agents =
    List.filter_map
      (fun ((Protocol.Agent_id id as agent), goal, task, title) ->
        match List.mem goal arranging with
        | true -> None
        | false ->
            let named = Option.value ~default:(short task) title in
            let latest = latest_of agent in
            drafted Agent id ~title:named ~own:[] ~derived:[ named; id ]
              ~about:(joined [ task; (match latest with `Working said | `Over said -> said) ])
              ~state:(match (latest, ended goal) with `Working said, false -> Open (joined [ "working"; said ]) | `Working _, true | `Over _, _ -> Closed)
              (Conversation { goal }))
      spawned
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
          ~state:(Option.fold ~none:Closed ~some:(fun _ -> Open "here") here)
          Presence)
      people
  in
  let diffs, evidence =
    List.split
      (List.filter_map
         (function
           | Protocol.Diff_staged { diff = Diff_id id as diff; author; claim; hunks; _ } ->
               let files = String.concat ", " (List.sort_uniq compare (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks)) in
               let state = match standing diff with `Waiting -> Open "waiting in the review queue" | `Ruled _ -> Closed in
               Some
                 ( drafted Diff id ~title:(short claim) ~own:[] ~derived:[ short claim; id ] ~about:(joined [ claim; files; standing_text diff ]) ~state Document,
                   match author with
                   | By_agent _ ->
                       drafted Evidence id ~title:("Evidence for " ^ short claim) ~own:[] ~derived:[ "evidence " ^ id; "evidence for " ^ short claim ]
                         ~about:(joined [ "the evidence card of " ^ claim; files; standing_text diff ])
                         ~state
                         (Panel { view = "room"; dock = Right_dock })
                   | By_person | By_widget _ | By_question _ -> None )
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
              ~state:(match resolved comment with true -> Closed | false -> Open ("open on " ^ on))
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
          ~state:(match List.mem path focused with true -> Open "in the editor" | false -> Closed)
          Document)
      (List.sort_uniq compare (seen.files @ touched @ focused @ List.filter_map (fun (presence : presence) -> presence.file) seen.present))
  in
  let integrations =
    List.filter_map
      (fun (integration : integration) ->
        drafted Integration integration.name ~title:integration.title ~own:[] ~derived:[ integration.title; Names.of_module integration.name ]
          ~about:("the integration " ^ integration.title) ~state:Closed
          (Panel { view = "integrations"; dock = Code_dock }))
      (List.sort_uniq compare seen.integrations)
  in
  let settings =
    List.filter_map
      (fun (id, own, about) ->
        drafted Setting id ~title:(String.capitalize_ascii (List.hd own)) ~own ~derived:[] ~about ~state:Closed (Panel { view = "settings"; dock = Code_dock }))
      [
        ("model", [ "model"; "модель"; "модели" ], "which model the agents use");
        ("budget", [ "budget setting"; "default budget"; "настройка бюджета" ], "how many tokens a goal may spend");
        ("autonomy", [ "autonomy"; "автономия" ], "what runs without asking");
        ("place", [ "where work lands" ], "whether work lands for the person or the team");
      ]
  in
  let commands =
    List.filter_map
      (fun (command : command) -> drafted Command command.id ~title:command.title ~own:[] ~derived:[ command.title ] ~about:command.title ~state:Closed Runnable)
      seen.commands
  in
  let machines =
    List.filter_map
      (fun (machine : machine) ->
        match machine.reach with
        | Here ->
            drafted Machine "local" ~title:("This machine (" ^ machine.alias ^ ")")
              ~own:[ "this machine"; "this computer"; "local machine"; "эта машина"; "этот компьютер"; "локальная машина" ]
              ~derived:[ machine.alias; "local" ] ~about:("this machine, " ^ machine.alias) ~state:(Open "this machine") Document
        | Reached about ->
            drafted Machine machine.alias ~title:machine.alias ~own:[] ~derived:[ machine.alias; machine.alias ^ " machine" ]
              ~about:(joined [ "the machine " ^ machine.alias; about ]) ~state:(Open about) Document
        | Known ->
            drafted Machine machine.alias ~title:machine.alias ~own:[] ~derived:[ machine.alias; machine.alias ^ " machine" ]
              ~about:(joined [ "the machine " ^ machine.alias; "not connected" ]) ~state:Closed Document)
      seen.machines
  in
  let terminals =
    List.filter_map
      (fun (terminal : terminal) ->
        let folder = match terminal.cwd with "" | "." -> "the project" | cwd -> cwd in
        drafted Terminal terminal.id ~title:terminal.title ~own:[]
          ~derived:([ terminal.title; "terminal " ^ terminal.id ] @ Option.to_list terminal.command)
          ~about:
            (joined
               [
                 "terminal " ^ terminal.title;
                 Option.value ~default:"" terminal.command;
                 "in " ^ folder;
                 (match terminal.run with Runs -> "running" | Ended None -> "ended" | Ended (Some code) -> "ended with " ^ string_of_int code);
               ])
          ~state:(match terminal.run with Runs -> Open ("running in " ^ folder) | Ended _ -> Closed)
          (Panel { view = "terminal"; dock = Bottom_dock }))
      seen.terminals
  in
  let threads =
    List.filter_map
      (fun (id, texts) ->
        let first = Option.value ~default:"" (List.nth_opt texts 0) in
        drafted Thread id ~title:(short first) ~own:[] ~derived:[ short first ]
          ~about:(joined [ String.concat " / " texts; (match List.length texts with 1 -> "1 question" | n -> string_of_int n ^ " questions") ])
          ~state:Closed
          (Panel { view = "threads"; dock = Bottom_dock }))
      (List.fold_left
         (fun asked (body : Protocol.body) ->
           match body with
           | Question_asked { conversation = Some (Conversation_id id); text; _ } -> (
               match List.mem_assoc id asked with
               | true -> List.map (fun (known, said) -> (known, match known = id with true -> said @ [ text ] | false -> said)) asked
               | false -> asked @ [ (id, [ text ]) ])
           | _ -> asked)
         [] bodies)
  in
  let budgets =
    let goal_of agent = List.find_map (fun (spawned, goal, _, _) -> match spawned = agent with true -> Some goal | false -> None) spawned in
    let ticked =
      List.filter_map
        (fun (event : Protocol.event) ->
          match event.body with
          | Budget_tick { agent; input_tokens; output_tokens; cached_tokens; _ } ->
              let cached = Option.value ~default:0 cached_tokens in
              Some (event.ts, goal_of agent, input_tokens - cached + (cached / 10) + output_tokens)
          | Question_answered { tokens; _ } -> Some (event.ts, None, tokens)
          | _ -> None)
        events
    in
    let tokens n = match n >= 1000 with false -> string_of_int n ^ " tokens" | true -> Printf.sprintf "%d,%03d tokens" (n / 1000) (n mod 1000) in
    let spent_by goal = List.fold_left (fun sum (_, of_goal, spent) -> match of_goal = Some goal with true -> sum + spent | false -> sum) 0 ticked in
    let raised goal budget =
      List.fold_left (fun budget (body : Protocol.body) -> match body with Goal_budget_raised { goal = raised; budget; _ } when raised = goal -> budget | _ -> budget) budget bodies
    in
    let latest =
      List.fold_left
        (fun kept (body : Protocol.body) ->
          match body with Goal_launched { goal; budget; _ } when not (List.mem goal arranging) -> List.remove_assoc goal kept @ [ (goal, budget) ] | _ -> kept)
        [] bodies
    in
    let spent_of goal budget = tokens (spent_by goal) ^ " of " ^ tokens (raised goal budget) in
    Option.to_list
      (drafted Budget "today" ~title:"Today's spend"
         ~own:[ "budget"; "бюджет"; "today's spend"; "spend today"; "spending"; "расход"; "расходы"; "траты" ]
         ~derived:[ "budget today"; "бюджет сегодня" ]
         ~about:
           (joined
              (("spent today: " ^ tokens (List.fold_left (fun sum (at, _, spent) -> match at >= seen.today with true -> sum + spent | false -> sum) 0 ticked))
              :: List.filter_map
                   (fun (goal, budget) ->
                     match ended goal with
                     | true -> None
                     | false -> Option.map (fun text -> short text ^ ": " ^ spent_of goal budget) (List.assoc_opt goal goals))
                   latest))
         ~state:Closed
         (Panel { view = "settings"; dock = Code_dock }))
    @ List.filter_map
        (fun ((Protocol.Goal_id id as goal), budget) ->
          Option.bind (List.assoc_opt goal goals) (fun text ->
              drafted Budget id ~title:("Budget of " ^ short text) ~own:[] ~derived:[ "budget of " ^ short text; "budget " ^ id ]
                ~about:(joined [ "the budget of " ^ text; spent_of goal budget ^ " spent"; (match ended goal with true -> "ended" | false -> "running") ])
                ~state:Closed (Conversation { goal })))
        latest
  in
  let store_apps =
    List.filter_map
      (fun (app : store_app) ->
        Option.map
          (fun (draft : draft) ->
            {
              draft with
              messages =
                (match app.holding with
                | Listed -> [ "install" ]
                | Installed { newer = None; _ } -> [ "open"; "remove" ]
                | Installed { newer = Some _; _ } -> [ "open"; "update"; "remove" ]);
            })
          (drafted Store_app app.name ~title:app.title ~own:[]
             ~derived:[ app.name; app.title; app.name ^ " app"; app.title ^ " app"; "the " ^ app.name ^ " app in the store" ]
             ~about:
               (joined
                  [
                    app.summary;
                    "in the IDE Store";
                    (match app.holding with
                    | Listed -> "not installed"
                    | Installed { version; newer = None } -> "installed, " ^ version
                    | Installed { version; newer = Some newer } -> "installed, " ^ version ^ ", " ^ newer ^ " available");
                  ])
             ~state:(match app.holding with Listed -> Closed | Installed { version; _ } -> Open ("installed, " ^ version))
             Document))
      seen.store_apps
  in
  let pointing = [ "this"; "that"; "here"; "it"; "это"; "то"; "его"; "её"; "ее"; "сюда"; "эту"; "этот" ] @ seen.custom.pointing in
  let drafts =
    views @ widgets @ layouts @ packs @ layers @ sessions @ agents @ persons @ List.filter_map Fun.id diffs @ List.filter_map Fun.id evidence @ comments @ files
    @ integrations @ settings @ commands @ machines @ terminals @ threads @ budgets @ store_apps
    |> List.filter (fun (draft : draft) -> not (List.mem draft.ref seen.custom.hidden))
    |> List.fold_left (fun kept (draft : draft) -> match List.exists (fun (other : draft) -> other.ref = draft.ref) kept with true -> kept | false -> draft :: kept) []
    |> List.rev
    |> List.map (fun (draft : draft) -> { draft with own = draft.own @ List.concat_map snd (List.filter (fun (aliased, _) -> aliased = draft.ref) seen.custom.aliases) })
  in
  let owned = List.concat_map (fun (draft : draft) -> List.map (fun name -> (Names.key name, draft.ref)) draft.own) drafts in
  let entries =
    List.map
      (fun (draft : draft) ->
        let ref = draft.ref in
        let kept = List.filter (fun name -> List.for_all (fun (key, owner) -> key <> Names.key name || owner = ref) owned) draft.derived in
        let names =
          List.rev
            (snd
               (List.fold_left
                  (fun (keys, names) name ->
                    let key = Names.key name in
                    match key = "" || List.mem key keys || List.mem key pointing with true -> (keys, names) | false -> (key :: keys, name :: names))
                  ([], []) (draft.own @ kept)))
        in
        let seen_by =
          match ref.kind with
          | File -> present_on ref.id
          | _ ->
              List.filter_map
                (fun (presence : presence) -> Option.bind presence.item (fun item -> match item = Ref.to_uri ref with true -> Some presence.name | false -> None))
                seen.present
        in
        {
          ref;
          title = draft.title;
          names;
          about = draft.about;
          can =
            {
              acts =
                (match draft.place with
                | Panel _ -> [ Show; Hide; Move; Focus ]
                | Conversation _ -> [ Show; Focus; Chat ]
                | Document -> [ Show; Focus ]
                | Presence -> [ Show; Focus; Follow ]
                | Arrangement -> [ Show; Switch ]
                | Runnable -> [ Show ]
                | Inside _ -> [ Show; Focus ]);
              messages = draft.messages;
              commands = List.filter_map (fun (command : command) -> match command.takes = Some ref with true -> Some command.title | false -> None) seen.commands;
            };
          where =
            {
              place = draft.place;
              state = (match (draft.state, seen_by) with Closed, _ :: _ -> Open ("open for " ^ String.concat ", " seen_by) | state, _ -> state);
              seen_by;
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
  { entries; focus = seen.focus; named; present = seen.present; pointing; agents = seen.custom.agents; admits = (fun _ -> true) }

let entries t = t.entries

let find t (ref : Ref.t) =
  Option.fold
    ~none:
      (match (ref.kind, t.admits ref) with
      | File, true ->
          Some
            {
              ref;
              title = ref.id;
              names = [ ref.id ];
              about = ref.id;
              can = { acts = [ Show; Focus ]; messages = []; commands = [] };
              where = { place = Document; state = Closed; seen_by = [] };
            }
      | _, (true | false) -> None)
    ~some:Option.some
    (List.find_opt (fun (entry : entry) -> entry.ref = ref) t.entries)

let focus t = t.focus

let named t ~within =
  let ours, others = List.partition (fun (goal, _) -> Some goal = within) t.named in
  List.map snd (ours @ others)

let present t = t.present
let pointing t = t.pointing

let for_agents t ~shown =
  let seen (ref : Ref.t) = (match t.agents with Every_kind -> true | Only_kinds kinds -> List.mem ref.kind kinds) && shown ref in
  {
    t with
    entries = List.filter (fun (entry : entry) -> seen entry.ref) t.entries;
    focus = Option.bind t.focus (fun ref -> match seen ref with true -> Some ref | false -> None);
    named = List.filter (fun (_, ref) -> seen ref) t.named;
    present = [];
    admits = (fun ref -> seen ref && t.admits ref);
  }

let acted = function Show -> "show" | Hide -> "hide" | Move -> "move" | Focus -> "focus" | Chat -> "chat" | Follow -> "follow" | Switch -> "switch"

module Wire = struct
  open Jsonkit.Primitives

  type actions = { acts : string list; messages : string list; commands : string list } [@@deriving to_json]
  type location = { place : string; state : string; seen_by : string list } [@@deriving to_json]

  type entry = {
    ref_ : string; [@key "ref"]
    kind : string;
    title : string;
    names : string list;
    about : string;
    can : actions;
    where : location;
  }
  [@@deriving to_json]
end

let json (entry : entry) =
  let dock : Protocol.dock_side -> string = function Code_dock | Left_dock -> "the left dock" | Right_dock -> "the right dock" | Bottom_dock -> "the bottom dock" in
  (Wire.entry_to_json
     {
       ref_ = Ref.to_uri entry.ref;
       kind = Ref.word entry.ref.kind;
       title = entry.title;
       names = entry.names;
       about = entry.about;
       can = { acts = List.map acted entry.can.acts; messages = entry.can.messages; commands = entry.can.commands };
       where =
         {
           place =
             (match entry.where.place with
             | Panel { view; dock = side } -> "the " ^ view ^ " view, in " ^ dock side
             | Conversation { goal = Goal_id goal } -> "the chat of goal " ^ goal
             | Document -> "the centre"
             | Presence -> "followed"
             | Arrangement -> "switched to"
             | Runnable -> "run"
             | Inside container -> "inside " ^ Ref.to_uri container);
           state = (match entry.where.state with Open where -> "open: " ^ where | Closed -> "closed");
           seen_by = entry.where.seen_by;
         };
     }
    :> Yojson.Safe.t)
