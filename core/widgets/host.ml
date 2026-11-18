(** A widget whose file compiled: its program, its model, and what it was last fed and drew. *)
type running = {
  program : Interp.t;
  live : Live.t;
  fed : (string * string) list;
  view : Value.t option;
  drawn : drawn option;
}

(** The last tree sent for a widget, and how many patches went out since that full tree. *)
and drawn = { tree : Yojson.Safe.t; version : int; since_full : int }

(** What became of a widget file the last time it was built. *)
type built = Running of running | Broken

(** A widget file as last built: its modification time, and the integrations it was built against. *)
type entry = { stamp : float; generation : int; built : built }

type t = {
  log : Log.t;
  hub : Integration.Hub.t;
  project : string;
  folder : string;
  teaide : Device.t list;
  brief : string;
  session : Protocol.session_id;
  entries : (string, entry) Hashtbl.t;
  lock : Lwt_mutex.t;
}

(** What widgets can listen to at one moment: the log's rows, then the integrations' data, and the host that answers their calls. *)
type bus = { rows : (string * Yojson.Safe.t) list; host : t }

let create log ~hub ~project ~session =
  {
    log;
    hub;
    project;
    folder = Filename.concat project "widgets";
    teaide =
      Result.fold ~ok:(fun device -> [ device ]) ~error:(fun _ -> [])
        (Device.hosted ~name:"Teaide"
           ~source:
             (String.concat "\n"
                [
                  "module Teaide exposing (createWidget)";
                  "";
                  "{-| TeaIDE itself. createWidget writes widgets/Name.elm over one integration tool from { integration, tool, arguments, name (optional) }, answers { widget }, and fails with a reason code.";
                  "-}";
                  "";
                  "import Agent exposing (Task)";
                  "import Json.Decode as Decode";
                  "import Json.Encode as Encode";
                  "";
                  "";
                  "createWidget : Encode.Value -> Task String Decode.Value";
                  "createWidget arguments =";
                  "    Elm.Kernel.Agent.call \"teaide.create_widget\" arguments";
                  "";
                ])
           ~calls:
             [ ("teaide.create_widget", Value.Irreversible { question = "teaide: create_widget"; declined = Value.V_string "declined" }) ]);
    brief = List.fold_left Filename.concat project [ ".teaide"; "brief.md" ];
    session;
    entries = Hashtbl.create 8;
    lock = Lwt_mutex.create ();
  }

let append t body = ignore (Log.append t.log ~session:t.session body)

let explained = function
  | `Interp Interp.Budget_exhausted -> "Виджет превысил бюджет шагов и остановлен."
  | `Interp (Interp.Crashed reason) -> "Виджет упал: " ^ reason
  | `Interp (Interp.Stuck reason) -> "Сбой интерпретатора: " ^ reason
  | `Undeclared (global : Value.global) -> "Нет объявления " ^ global.module_name ^ "." ^ global.name
  | `Live reason -> reason

let devices t = t.teaide @ Integration.Hub.devices t.hub

let taken t =
  [
    "Bus"; "Widget"; "Feed"; "Auto"; "Live"; "Main"; "Agent"; "Basics"; "List"; "Maybe"; "Result"; "String"; "Char";
    "Tuple"; "Dict"; "Set"; "Array"; "Platform"; "Task"; "Json"; "Debug"; "Time"; "Random"; "Http"; "Html"; "Svg";
    "Browser"; "Url"; "Parser"; "Bitwise";
  ]
  @ List.filter_map (function Device.Hosted hosted -> Some hosted.name | _ -> None) (devices t)

let make t order = Blueprint.written t.hub ~project:t.project ~taken:(taken t) order
let bus (t : t) = { rows = Rows.sources (Log.since t.log 0); host = t }

let data bus source =
  match List.assoc_opt source bus.rows with
  | Some rows -> Some rows
  | None -> List.assoc_opt source (Integration.Hub.read bus.host.hub [ source ])

let ran bus program task =
  let handler =
    Handler.booted Handler.Boot.standard
      ~class_of:(Handler.class_of (devices bus.host))
      ~rules:(fun _ _ -> Handler.Allow)
      ~person:(fun question ->
        Lwt.return
          (if String.starts_with ~prefix:"teaide:" question then Device.Agrees else Integration.Hub.consent bus.host.hub question))
      ~journal:(fun handler -> handler)
      (Handler.answering (fun ~name argument ->
           let unknown () = Lwt.return_error (Value.V_string ("Нет такого источника: " ^ name)) in
           if String.starts_with ~prefix:"listen." name then
             Option.fold ~none:(unknown ()) ~some:(fun json -> Lwt.return_ok (Value.V_json json))
               (data bus (String.sub name 7 (String.length name - 7)))
           else if name = "teaide.create_widget" then
             Lwt.return
               (Option.fold
                  ~none:(Error (Value.V_string "malformed"))
                  ~some:(fun order ->
                    Result.fold
                      ~ok:(fun (Protocol.Widget_id widget) -> Ok (Value.V_json (`Assoc [ ("widget", `String widget) ])))
                      ~error:(fun (`Blueprint reason) ->
                        Error
                          (Value.V_string
                             Yojson.Safe.Util.(
                               Protocol.inbound_to_json (Replied (Widget_rejected { reason }))
                               |> member "reply" |> member "payload" |> member "reason" |> member "tag" |> to_string)))
                      (make bus.host order))
                  (Option.bind
                     (Result.to_option
                        (Protocol.command_of_json
                           (`Assoc
                              [
                                ("kind", `String "widget.create");
                                ("payload", match snd (Value.plain argument) with Value.V_json json -> json | _ -> `Null);
                              ])))
                     Blueprint.ordered))
           else Option.value ~default:(unknown ()) (Integration.Hub.answer bus.host.hub ~name argument)))
  in
  Lwt.map
    (fun (outcome, ()) ->
      match (outcome : Handler.outcome) with
      | Finished (Ok message) -> Ok message
      | Finished (Error (`Interp error)) -> Error (explained (`Interp error))
      | Finished (Error (`Failed _)) -> Error "Задача виджета закончилась ошибкой."
      | Finished (Error `Exhausted) -> Error "Виджет исчерпал бюджет вызовов."
      | Stopped _ -> Error "Вызов виджета заблокирован политикой."
      | Reached _ -> Error "Виджет дошёл до дыры в программе.")
    (Handler.interpret handler program () task)

let settled bus program live tasks =
  let open Lwt_result.Syntax in
  let rec go fuel live tasks =
    match tasks with
    | [] -> Lwt.return_ok live
    | _ when fuel = 0 -> Lwt.return_error "Виджет порождает команды без конца."
    | task :: rest ->
        let* message = ran bus program task in
        let* live, more = Lwt.return (Result.map_error explained (Live.updated live message)) in
        go (fuel - 1) live (rest @ more)
  in
  go 64 live tasks

let redrawn t name running =
  match Live.drawn running.live with
  | Error error -> Error (explained error)
  | Ok view ->
      let tree = Wire.json view in
      let widget = Protocol.Widget_id name in
      let full version =
        append t (Widget_tree { widget; tree });
        Some { tree; version; since_full = 0 }
      in
      let drawn =
        match running.drawn with
        | None -> full 0
        | Some previous -> (
            match Wire.diff previous.tree tree with
            | [] -> Some previous
            | edits ->
                let edits = `List (List.map Wire.edit_json edits) in
                let version = previous.version + 1 in
                if previous.since_full >= 50 || String.length (Yojson.Safe.to_string edits) * 2 > String.length (Yojson.Safe.to_string tree)
                then full version
                else begin
                  append t (Widget_patch { widget; version; edits });
                  Some { tree; version; since_full = previous.since_full + 1 }
                end)
      in
      Ok { running with view = Some view; drawn }

let broken t name report =
  append t (Widget_failed { widget = Widget_id name; report });
  Broken

let moved t name running =
  let open Lwt_result.Syntax in
  let bus = bus t in
  let rec listened fuel (running : running) =
    let* listens = Lwt.return (Result.map_error explained (Live.listening running.live)) in
    let running =
      { running with fed = List.filter (fun (source, _) -> List.exists (fun (l : Live.listening) -> l.source = source) listens) running.fed }
    in
    let fed source = Yojson.Safe.to_string (Option.value ~default:`Null (data bus source)) in
    let unfed (listening : Live.listening) =
      match data bus listening.source with
      | None | Some `Null -> false
      | Some _ -> List.assoc_opt listening.source running.fed <> Some (fed listening.source)
    in
    match List.find_opt unfed listens with
    | None -> Lwt.return_ok running
    | Some _ when fuel = 0 -> Lwt.return_error "Подписки виджета не успокаиваются."
    | Some listening ->
        let* message = ran bus running.program listening.task in
        let* live, tasks = Lwt.return (Result.map_error explained (Live.updated running.live message)) in
        let* live = settled bus running.program live tasks in
        listened (fuel - 1)
          {
            running with
            live;
            fed =
              (listening.source, fed listening.source)
              :: List.remove_assoc listening.source running.fed;
          }
  in
  Lwt.map
    (fun result ->
      match Result.bind result (redrawn t name) with
      | Ok running -> Running running
      | Error report -> broken t name report)
    (listened 32 running)

let build (t : t) name file =
  let main = { Value.module_name = name; name = "main" } in
  if List.mem name (taken t) then
    Lwt.return (broken t name ("Имя " ^ name ^ " занято."))
  else
    match
      Lang.compile_modules
        (Lang.Calls.plugging (devices t) Lang.Calls.pure)
        [
          ("Bus", Library.bus);
          ("Widget", Library.widget);
          ("Feed", Library.feed);
          ("Auto", Library.auto);
          (name, In_channel.with_open_bin file In_channel.input_all);
        ]
        ~entries:[ main ]
    with
    | Error report -> Lwt.return (broken t name report)
    | Ok modules -> (
        let program = Interp.load ~budget:(Each 5_000_000) modules in
        match Live.started program main with
        | Error error -> Lwt.return (broken t name (explained error))
        | Ok (live, tasks) ->
            let running = { program; live; fed = []; view = None; drawn = None } in
            Lwt.bind (settled (bus t) program live tasks) (function
              | Error report -> Lwt.return (broken t name report)
              | Ok live ->
                  let sources =
                    Result.fold ~error:(fun _ -> [])
                      ~ok:
                        (List.map (fun (l : Live.listening) ->
                             match String.index_opt l.source '/' with
                             | Some slash when String.starts_with ~prefix:"mcp:" l.source -> String.sub l.source 4 (slash - 4)
                             | _ -> l.source))
                      (Live.listening live)
                    |> List.sort_uniq compare
                  in
                  append t (Widget_installed { widget = Widget_id name; title = name; source = String.concat ", " sources });
                  moved t name { running with live }))

let run (t : t) =
  let scan () =
    match Sys.readdir t.folder with
    | exception Sys_error _ -> Lwt.return_unit
    | names ->
        Array.to_list names
        |> Lwt_list.iter_s (fun file ->
               let name = Filename.remove_extension file and path = Filename.concat t.folder file in
               match (Filename.extension file, (Unix.stat path).st_mtime) with
               | ".elm", stamp when String.length name > 0 && Char.uppercase_ascii name.[0] = name.[0] -> (
                   let generation = Integration.Hub.generation t.hub in
                   match Hashtbl.find_opt t.entries name with
                   | Some entry when entry.stamp = stamp && entry.generation = generation -> Lwt.return_unit
                   | Some _ | None ->
                       Lwt.map (fun built -> Hashtbl.replace t.entries name { stamp; generation; built }) (build t name path))
               | _ -> Lwt.return_unit
               | exception Unix.Unix_error _ -> Lwt.return_unit)
  in
  let draw () =
    Hashtbl.fold (fun name entry acc -> (name, entry) :: acc) t.entries []
    |> Lwt_list.iter_s (fun (name, entry) ->
           match entry.built with
           | Broken -> Lwt.return_unit
           | Running running -> Lwt.map (fun built -> Hashtbl.replace t.entries name { entry with built }) (moved t name running))
  in
  let briefed generation =
    if generation <> Integration.Hub.generation t.hub then begin
      let modules =
        List.filter_map
          (function Device.Hosted hosted -> Some ("```elm\n" ^ hosted.source ^ "```") | _ -> None)
          (devices t)
      in
      Out_channel.with_open_bin t.brief (fun channel ->
          output_string channel
            (String.concat "\n\n"
               ([
                  "# Как писать виджет TeaIDE";
                  "Виджет — файл widgets/Имя.elm на Dartea (Elm). Модуль выставляет main: `Widget.live источник view` или `Live.program { init, update, view, subscriptions }`. Рисовать только конструкторами модуля Widget. Читать журнал через Bus, интеграции через их модули: `ИмяFeed аргументы ToMsg` в subscriptions, действия `Live.attempt ToMsg (имя аргументы)`.";
                  "## Widget";
                  "```elm\n" ^ Library.widget ^ "```";
                  "## Bus";
                  "```elm\n" ^ Library.bus ^ "```";
                  "## Feed";
                  "```elm\n" ^ Library.feed ^ "```";
                  "## Auto";
                  "Start every widget from Auto, then customise it. `main = Auto.feed \"Sprint issues\" (Jira.searchJiraIssuesUsingJqlFeed (Encode.object []))` draws any source with no view to write: a list of flat objects as a table, a list of {time, value} as a line chart, an object as key-value pairs and metrics, nested objects as an accordion, status-like fields as tags, {error} as an error notification. `Auto.tool \"Outline\" [ Auto.required (Auto.text \"path\" \"src/x.ml\") ] Lsp.lspDocumentSymbolsFeed` adds a live form for the arguments (Auto.text, query, number, toggle, choice, values, json). `Auto.across \"Problems\" \"path\" [ \"src/a.ml\" ] [] Lsp.lspDiagnosticsFeed` merges one source per value of an argument. `Auto.action \"Title\" [ ... ] Jira.transitionJiraIssue` runs a changing tool by hand. `Auto.bus \"Agents\" \"agents\"` draws a Bus source. Inside your own view, `Auto.view value` draws any Decode.Value. When that is not enough, decode the fields you need and compose Widget patterns yourself.";
                  "```elm\n" ^ Library.auto ^ "```";
                  "## Интеграции";
                ]
               @ modules)))
    end;
    Integration.Hub.generation t.hub
  in
  let rec loop seen generation =
    Lwt.bind (Lwt.pick [ Lwt.map ignore (Log.after t.log seen); Integration.Hub.changed t.hub; Lwt_unix.sleep 0.7 ]) (fun () ->
        let now = Log.last t.log and generation = briefed generation in
        Lwt.bind
          (Lwt_mutex.with_lock t.lock (fun () ->
               Lwt.map
                 (fun () ->
                   Integration.Hub.keep t.hub
                     (Hashtbl.fold
                        (fun _ entry sources ->
                          match entry.built with
                          | Running running ->
                              Result.fold ~error:(fun _ -> sources)
                                ~ok:(List.fold_left (fun sources (l : Live.listening) -> l.source :: sources) sources)
                                (Live.listening running.live)
                          | Broken -> sources)
                        t.entries []))
                 (Lwt.bind (scan ()) draw)))
          (fun () -> loop now generation))
  in
  if not (Sys.file_exists t.folder) then Sys.mkdir t.folder 0o755;
  Lwt.bind (Integration.Hub.connected t.hub) (fun () -> loop (Log.last t.log) (-1))

let event t ~widget:(Protocol.Widget_id name) ~path ~text ~reply =
  let notice text = reply (Protocol.Notice { text }) in
  let steps =
    match path with
    | `List items ->
        List.fold_right
          (fun item rest ->
            Option.bind rest (fun rest ->
                match item with
                | `Int index -> Some (Wire.Index index :: rest)
                | `String key -> Some (Wire.Key key :: rest)
                | _ -> None))
          items (Some [])
    | _ -> None
  in
  Lwt_mutex.with_lock t.lock (fun () ->
      match (Hashtbl.find_opt t.entries name, steps) with
      | Some ({ built = Running ({ view = Some view; _ } as running); _ } as entry), Some steps -> (
          let arguments = Option.fold ~none:[] ~some:(fun text -> [ Value.V_string text ]) text in
          match Result.bind (Live.message running.live ~view steps arguments) (Live.updated running.live) with
          | Error error -> notice ("Виджет не принял событие: " ^ explained error)
          | Ok (live, tasks) ->
              Lwt.bind (settled (bus t) running.program live tasks) (function
                | Error report ->
                    Hashtbl.replace t.entries name { entry with built = broken t name report };
                    Lwt.return_unit
                | Ok live ->
                    Lwt.map
                      (fun built -> Hashtbl.replace t.entries name { entry with built })
                      (moved t name { running with live })))
      | _, None -> notice "Путь события виджета не разобран."
      | _ -> notice ("Виджет " ^ name ^ " сейчас не работает."))
