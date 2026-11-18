(** Where an asked thing stands in the log. *)
type 'a pending = Open of 'a | Settled | Missing

let handle log project ~session ~reply (command : Protocol.command) =
  let notice text = reply (Protocol.Notice { text }) in
  let pending opens settles =
    List.fold_left
      (fun state (event : Protocol.event) ->
        match (opens event.body, settles event.body) with
        | Some opened, _ -> Open opened
        | None, `Settles -> Settled
        | None, `Other -> state)
      Missing (Log.since log 0)
  in
  let diff_state diff =
    pending
      (function Protocol.Diff_staged staged when staged.diff = diff -> Some (staged.author, staged.hunks) | _ -> None)
      (function
        | Protocol.Diff_accepted settled when settled.diff = diff -> `Settles
        | Protocol.Diff_returned settled when settled.diff = diff -> `Settles
        | _ -> `Other)
  in
  let refused state =
    match state with
    | Settled -> notice "Это уже решено."
    | Missing | Open _ -> notice "Такого в логе нет."
  in
  let append body =
    ignore (Log.append log ~session body);
    Lwt.return_unit
  in
  let path text found =
    match Workspace.Path.parse project text with
    | Ok path -> found path
    | Error (`Path Workspace.Path.Outside) -> notice ("Путь вне проекта: " ^ text)
    | Error (`Path Workspace.Path.Missing) -> notice ("Нет такого файла: " ^ text)
  in
  let text_of path found =
    match Workspace.read path with
    | Workspace.Text { text; version } -> found text version
    | Workspace.Binary -> notice ("Двоичный файл, не открываю: " ^ Workspace.Path.relative path)
    | Workspace.Too_large size -> notice (Printf.sprintf "Файл больше 2 МБ (%d байт), открой его снаружи." size)
  in
  match command with
  | Log_since _ -> Lwt.return_unit
  | Widget_event _ -> notice "Событие виджета пришло не в тот обработчик."
  | Tool_call _ -> notice "Вызов интеграции пришёл не в тот обработчик."
  | Widget_create _ | Widget_create_from_bus _ -> notice "A widget order reached the wrong handler."
  | Input_submit _ ->
      notice "Маршрутизатор ещё не подключён: ядро ждёт библиотеки teagent (docs/requests.md, R-T4)."
  | Diff_accept { diff } -> (
      match diff_state diff with
      | Open (Protocol.By_agent _, _) -> append (Diff_accepted { diff })
      | Open (Protocol.By_person, hunks) ->
          let applied =
            List.map
              (fun (hunk : Protocol.hunk) ->
                Result.bind
                  (Result.map_error (fun (`Path _) -> hunk.file) (Workspace.Path.parse project hunk.file))
                  (fun path ->
                    match Workspace.read path with
                    | Workspace.Text { text; _ } when text = hunk.before -> Ok (path, hunk.after)
                    | _ -> Error hunk.file))
              hunks
          in
          (match List.find_map (function Error file -> Some file | Ok _ -> None) applied with
          | Some file -> notice ("Файл изменился после правки, дифф не применён: " ^ file)
          | None ->
              List.iter (function Ok (path, text) -> Workspace.write path text | Error _ -> ()) applied;
              append (Diff_accepted { diff }))
      | state -> refused state)
  | Diff_return { diff; note } -> (
      match diff_state diff with Open _ -> append (Diff_returned { diff; note }) | state -> refused state)
  | Decision_answer { decision; choice } -> (
      match
        pending
          (function Protocol.Decision_asked asked when asked.decision = decision -> Some () | _ -> None)
          (function
            | Protocol.Decision_answered answered when answered.decision = decision -> `Settles
            | _ -> `Other)
      with
      | Open () -> append (Decision_answered { decision; choice })
      | state -> refused state)
  | File_list { query } -> reply (File_listed { query; paths = Workspace.list project ~query })
  | File_open { path = text } ->
      path text (fun found ->
          text_of found (fun text version ->
              reply (File_opened { path = Workspace.Path.relative found; text; version })))
  | File_save { path = text; base; text = edited } ->
      path text (fun found ->
          text_of found (fun current version ->
              if version <> base then notice "Файл изменился, пока ты его правил. Открой заново."
              else if current = edited then notice "Изменений нет."
              else
                Lwt.bind
                  (append
                     (Diff_staged
                        {
                          diff = Diff_id (Printf.sprintf "h%d" (Log.last log + 1));
                          author = By_person;
                          claim = "Правка руками: " ^ Workspace.Path.relative found;
                          hunks = [ { file = Workspace.Path.relative found; before = current; after = edited } ];
                        }))
                  (fun () -> notice "Правка ушла в очередь решений как дифф.")))
  | File_external { path = text } ->
      path text (fun found ->
          Workspace.reveal found;
          notice ("Открыто во внешнем редакторе: " ^ Workspace.Path.relative found))
