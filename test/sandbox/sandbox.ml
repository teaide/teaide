(** What a simulated agent does next. *)
type act =
  | Step of string
  | Stage of { claim : string; hunks : Protocol.hunk list }
  | Ask of { question : string; options : string list }
  | Fail of string
  | Finish of string

let hunks =
  [|
    {
      Protocol.file = "src/report.ml";
      before = "let export rows =\n  List.iter print_row rows\n\nlet print_row row =\n  print_endline (Row.to_string row)\n";
      after =
        "let export ~format rows =\n  match format with\n  | `Text -> List.iter print_row rows\n  | `Csv -> print_string (Csv.encode (List.map Row.cells rows))\n\nlet print_row row =\n  print_endline (Row.to_string row)\n";
    };
    {
      file = "src/csv.ml";
      before = "";
      after =
        "let quote cell =\n  if String.exists (fun c -> c = ',' || c = '\"') cell then\n    \"\\\"\" ^ String.concat \"\\\"\\\"\" (String.split_on_char '\"' cell) ^ \"\\\"\"\n  else cell\n\nlet encode rows =\n  String.concat \"\\n\" (List.map (fun row -> String.concat \",\" (List.map quote row)) rows)\n";
    };
    {
      file = "src/auth/session.ml";
      before =
        "let validate token =\n  match Store.find token with\n  | Some session -> Ok session\n  | None -> Error `Unknown\n";
      after =
        "let validate ~now token =\n  match Store.find token with\n  | Some session when Session.expires session > now -> Ok session\n  | Some _ -> Error `Expired\n  | None -> Error `Unknown\n";
    };
    {
      file = "test/test_csv.ml";
      before = "";
      after =
        "let () =\n  assert (Csv.encode [ [ \"a\"; \"b\" ] ] = \"a,b\");\n  assert (Csv.encode [ [ \"a,b\" ] ] = \"\\\"a,b\\\"\")\n";
    };
    {
      file = "src/http/router.ml";
      before = "let routes = [\n  get \"/report\" Report.show;\n]\n";
      after = "let routes = [\n  get \"/report\" Report.show;\n  get \"/report.csv\" (Report.export ~format:`Csv);\n]\n";
    };
  |]

let () =
  let project, root, drip =
    match Sys.argv with
    | [| _; project; root |] -> (project, root, None)
    | [| _; project; root; "--drip"; folder |] -> (project, root, Some folder)
    | _ -> failwith "usage: sandbox PROJECT SHELL_ROOT [--drip WIDGETS]"
  in
  Random.init 7;
  Array.iter
    (fun (hunk : Protocol.hunk) ->
      let file = Filename.concat project hunk.file in
      if hunk.before <> "" && not (Sys.file_exists file) then (
        ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname file ]));
        Out_channel.with_open_bin file (fun channel -> output_string channel hunk.before)))
    hunks;
  match Log.open_ ~dir:project with
  | Error _ -> failwith "cannot open the log"
  | Ok log ->
      let session = Protocol.Session_id "s_sandbox" in
      let append body = ignore (Log.append log ~session body) in
      let counter = ref (Log.last log) in
      let fresh prefix =
        incr counter;
        Printf.sprintf "%s%d" prefix !counter
      in
      let pause low high = Lwt_unix.sleep (low +. Random.float (high -. low)) in
      let rec awaited pick seq =
        Lwt.bind (Log.after log seq) (fun events ->
            Option.fold
              ~none:(awaited pick (seq + List.length events))
              ~some:Lwt.return
              (List.find_map (fun (event : Protocol.event) -> pick event.body) events))
      in
      let tick agent =
        append
          (Budget_tick { agent; input_tokens = 300 + Random.int 2500; output_tokens = 50 + Random.int 900 })
      in
      let pick_hunks () =
        List.init (1 + Random.int 2) (fun _ -> hunks.(Random.int (Array.length hunks)))
      in
      let rec run agent acts =
        match acts with
        | [] -> Lwt.return_unit
        | Step description :: rest ->
            append (Agent_step { agent; step = 1 + Random.int 9; description });
            tick agent;
            Lwt.bind (pause 1.5 4.) (fun () -> run agent rest)
        | Stage { claim; hunks } :: rest ->
            let diff = Protocol.Diff_id (fresh "d") in
            let from = Log.last log in
            append (Diff_staged { diff; author = By_agent agent; claim; hunks });
            Lwt.bind
              (awaited
                 (function
                   | Protocol.Diff_accepted settled when settled.diff = diff -> Some `Accepted
                   | Protocol.Diff_returned settled when settled.diff = diff -> Some (`Returned settled.note)
                   | _ -> None)
                 from)
              (function
                | `Accepted -> run agent rest
                | `Returned note ->
                    run agent
                      (Step ("переделывает: " ^ note)
                      :: Stage { claim = claim ^ " (после замечания)"; hunks = pick_hunks () }
                      :: rest))
        | Ask { question; options } :: rest ->
            let decision = Protocol.Decision_id (fresh "q") in
            let from = Log.last log in
            append (Decision_asked { decision; agent; question; options });
            Lwt.bind
              (awaited
                 (function
                   | Protocol.Decision_answered answered when answered.decision = decision -> Some answered.choice
                   | _ -> None)
                 from)
              (fun choice -> run agent (Step ("получил ответ: " ^ choice) :: rest))
        | Fail reason :: _ ->
            append (Agent_failed { agent; reason });
            Lwt.return_unit
        | Finish summary :: _ ->
            append (Agent_finished { agent; summary });
            Lwt.return_unit
      in
      let spawn goal parent task acts =
        let agent = Protocol.Agent_id (fresh "a") in
        append (Agent_spawned { agent; goal; parent; task });
        Lwt.bind (pause 0.5 1.5) (fun () -> run agent acts)
      in
      let worker task =
        let ending =
          match Random.int 5 with
          | 0 -> [ Step "гоняет dune test"; Fail "dune test: 2 упали" ]
          | 1 ->
              [
                Ask
                  {
                    question = "«" ^ task ^ "»: менять публичную сигнатуру или добавить новую функцию рядом?";
                    options = [ "Менять сигнатуру"; "Новая функция рядом" ];
                  };
                Stage { claim = task; hunks = pick_hunks () };
                Finish "готово";
              ]
          | _ -> [ Stage { claim = task; hunks = pick_hunks () }; Finish "готово" ]
        in
        Step "читает код" :: Step "пишет изменения" :: ending
      in
      let goal text tasks =
        let goal = Protocol.Goal_id (fresh "g") in
        append (Goal_created { goal; text });
        Lwt.bind (pause 0.5 1.) (fun () ->
            let planner = Protocol.Agent_id (fresh "a") in
            append (Agent_spawned { agent = planner; goal; parent = None; task = "Планировщик" });
            Lwt.bind
              (run planner [ Step "читает задачу"; Step "раскладывает на подзадачи" ])
              (fun () ->
                Lwt.join
                  (List.map (fun task -> spawn goal (Some planner) task (worker task)) tasks
                  @ [
                      Lwt.map
                        (fun () ->
                          append
                            (Agent_finished
                               { agent = planner; summary = Printf.sprintf "%d подзадачи" (List.length tasks) }))
                        (pause 0.2 0.5);
                    ])))
      in
      let files = Workspace.at project in
      let hub = Integration.Hub.start ~project ~path:(Integration.Hub.near Sys.executable_name) in
      let host = Widgets.Host.create log ~hub ~project ~session in
      let handle ~reply (command : Protocol.command) =
        match Widgets.Blueprint.ordered command with
        | Some order -> reply (Widgets.Blueprint.replied (Widgets.Host.make host order))
        | None -> (
            match command with
            | Input_submit { text } -> (
                match Maker.wish text with
                | Some wish ->
                    Lwt.async (fun () -> Maker.ask log ~project ~reply wish);
                    Lwt.return_unit
                | None ->
                    Lwt.async (fun () -> goal text [ "Разобрать: " ^ text; "Реализовать: " ^ text; "Тесты: " ^ text ]);
                    reply (Protocol.Notice { text = "Песочница: маршрутизатор изображается, создана цель." }))
            | Widget_event { widget; path; text } -> Widgets.Host.event host ~widget ~path ~text ~reply
            | Tool_call { call; integration; tool; arguments } ->
                Lwt.bind (Integration.Hub.call hub ~integration ~tool arguments) (function
                  | Ok result -> reply (Protocol.Tool_answered { call; result })
                  | Error reason -> reply (Protocol.Tool_refused { call; reason }))
            | _ -> Kernel.handle log files ~session ~reply command)
      in
      Lwt_main.run
        (Lwt.bind (Server.start ~root ~log { handle }) (fun started ->
             Printf.printf "%s\n%!" started.url;
             Lwt.async (fun () -> Widgets.Host.run host);
             Option.iter
               (fun folder ->
                 Lwt.async (fun () ->
                     Sys.readdir folder |> Array.to_list |> List.filter (fun file -> Filename.extension file = ".elm") |> List.sort compare
                     |> Lwt_list.iter_s (fun file ->
                            let name =
                              match String.index_opt file '-' with
                              | Some dash when dash > 0 && String.for_all (fun c -> c >= '0' && c <= '9') (String.sub file 0 dash) ->
                                  String.sub file (dash + 1) (String.length file - dash - 1)
                              | _ -> file
                            in
                            Lwt.bind (pause 2.5 3.5) (fun () ->
                                let text = In_channel.with_open_bin (Filename.concat folder file) In_channel.input_all in
                                Out_channel.with_open_bin (List.fold_left Filename.concat project [ "widgets"; name ]) (fun channel ->
                                    output_string channel text);
                                Lwt.return_unit))))
               drip;
             Lwt.async (fun () ->
                 Lwt.bind (pause 1. 1.5) (fun () ->
                     Lwt.join
                       [
                         goal "Добавить экспорт отчёта в CSV"
                           [ "Csv.encode"; "Report.export ~format"; "Маршрут /report.csv"; "Тесты экспорта" ];
                         Lwt.bind (pause 3. 5.) (fun () ->
                             goal "Сессии должны истекать" [ "Срок жизни сессии"; "Проверка в validate" ]);
                       ]));
             started.stopped))
