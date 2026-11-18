(** Where a language's server is in its life. *)
type state = Idle | Running of Lsp_session.t | Broken of string

(** A file as its language server holds it after a tool touched it. *)
type opened = { session : Lsp_session.t; uri : string; document : Lsp_text.t }

let ask (session : Lsp_session.t) capability meth params =
  match Lsp_json.member capability session.capabilities with
  | `Null | `Bool false -> Error (Printf.sprintf "Языковой сервер %s не умеет %s" session.name meth)
  | _ -> Lsp_session.request session meth (`Assoc params)

let spanned text range =
  let start = Lsp_text.place text (Lsp_json.member "start" range) and finish = Lsp_text.place text (Lsp_json.member "end" range) in
  [ ("line", `Int start.line); ("column", `Int start.column); ("endLine", `Int finish.line); ("endColumn", `Int finish.column) ]

let rec markdown = function
  | `String text -> text
  | `List parts -> String.concat "\n\n" (List.filter (fun part -> part <> "") (List.map markdown parts))
  | `Assoc _ as part -> (
      let value = Lsp_json.text (Lsp_json.member "value" part) in
      match Lsp_json.member "language" part with `String language -> Printf.sprintf "```%s\n%s\n```" language value | _ -> value)
  | _ -> ""

let named names json =
  Option.fold ~none:"" ~some:(fun kind -> if kind >= 1 && kind <= Array.length names then names.(kind - 1) else "") (Lsp_json.number json)

let symbol_kinds =
  [|
    "file"; "module"; "namespace"; "package"; "class"; "method"; "property"; "field"; "constructor"; "enum"; "interface"; "function";
    "variable"; "constant"; "string"; "number"; "boolean"; "array"; "object"; "key"; "null"; "enumMember"; "struct"; "event";
    "operator"; "typeParameter";
  |]

let lsp () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = Sys.getcwd () in
  let states = List.map (fun language -> (language, ref Idle)) Lsp_language.all in
  at_exit (fun () ->
      List.iter (fun (_, state) -> match !state with Running session -> Lsp_session.stop session | Idle | Broken _ -> ()) states);
  let session language =
    let state = List.assoc language states in
    let launch () =
      match Lsp_language.command language with
      | Lsp_language.Missing (_, hint) -> Error hint
      | Lsp_language.Found invocation -> (
          match Lsp_session.start ~root ~name:(Lsp_language.name language) invocation with
          | Ok started ->
              state := Running started;
              Ok started
          | Error reason ->
              state := Broken reason;
              Error reason)
    in
    match !state with
    | Running running -> (
        match Lsp_session.health running with
        | Lsp_session.Alive -> Ok running
        | Lsp_session.Exited _ ->
            Lsp_session.stop running;
            launch ())
    | Idle | Broken _ -> launch ()
  in
  let shown uri =
    let prefix = root ^ "/" in
    Option.fold ~none:uri
      ~some:(fun path ->
        if String.starts_with ~prefix path then String.sub path (String.length prefix) (String.length path - String.length prefix) else path)
      (Lsp_uri.to_path uri)
  in
  let reader session =
    let cache = Hashtbl.create 8 in
    fun uri ->
      match Hashtbl.find_opt cache uri with
      | Some text -> text
      | None ->
          let text =
            match Lsp_session.text session uri with
            | Some text -> text
            | None ->
                Lsp_text.of_string
                  (Option.fold ~none:""
                     ~some:(fun path -> try In_channel.with_open_bin path In_channel.input_all with Sys_error _ -> "")
                     (Lsp_uri.to_path uri))
          in
          Hashtbl.add cache uri text;
          text
  in
  let touch arguments =
    Result.bind (Result.bind (Tool.needed arguments "path") Files.inside) (fun path ->
        Result.bind (Lsp_language.of_path path) (fun (language, id) ->
            let file = Filename.concat root path in
            Result.bind
              (match Tool.text arguments "text" with
              | Some text -> Ok text
              | None -> (
                  match In_channel.with_open_bin file In_channel.input_all with
                  | exception Sys_error _ -> Error ("Нет файла " ^ path)
                  | text -> Ok text))
              (fun text ->
                Result.bind (session language) (fun session ->
                    let uri = Lsp_uri.of_path file in
                    Result.map (fun document -> { session; uri; document }) (Lsp_session.sync session ~uri ~language:id text)))))
  in
  let identified opened = ("textDocument", `Assoc [ ("uri", `String opened.uri) ]) in
  let pointed arguments =
    let number key =
      Option.to_result ~none:("Нужен аргумент " ^ key) (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key arguments))
    in
    Result.bind (number "line") (fun line ->
        Result.bind (number "column") (fun column ->
            Result.map
              (fun opened ->
                let place = { Lsp_text.line; column } in
                (opened, place, [ identified opened; ("position", Lsp_text.position opened.document place) ]))
              (touch arguments)))
  in
  let locations opened reply =
    let read = reader opened.session in
    `Assoc
      [
        ( "locations",
          `List
            (List.map
               (fun link ->
                 let uri = Lsp_json.text (Option.value ~default:(Lsp_json.member "uri" link) (Lsp_json.present (Lsp_json.member "targetUri" link))) in
                 let range =
                   Option.value ~default:(Lsp_json.member "range" link) (Lsp_json.present (Lsp_json.member "targetSelectionRange" link))
                 in
                 let start = Lsp_text.place (read uri) (Lsp_json.member "start" range) in
                 `Assoc [ ("path", `String (shown uri)); ("line", `Int start.line); ("column", `Int start.column) ])
               (match reply with `List links -> links | `Null -> [] | link -> [ link ])) );
      ]
  in
  let path = Tool.required "path" `String "Путь от корня проекта"
  and line = Tool.required "line" `Integer "Строка, с 1"
  and column = Tool.required "column" `Integer "Столбец в символах, с 1"
  and text = Tool.optional "text" `String "Текущий несохранённый текст файла; без него берётся файл с диска" in
  let tools =
    [
      {
        Tool.name = "lsp_diagnostics";
        about = "Ошибки и предупреждения языкового сервера для файла.";
        access = Tool.Reads;
        fields = [ path; text ];
        run =
          (fun arguments ->
            Result.map
              (fun opened ->
                `Assoc
                  [
                    ( "diagnostics",
                      `List
                        (List.map
                           (fun diagnostic ->
                             `Assoc
                               (spanned opened.document (Lsp_json.member "range" diagnostic)
                               @ [
                                   ( "severity",
                                     `String
                                       (match Lsp_json.number (Lsp_json.member "severity" diagnostic) with
                                       | Some 2 -> "warning"
                                       | Some 3 -> "info"
                                       | Some 4 -> "hint"
                                       | _ -> "error") );
                                   ("message", `String (Lsp_json.text (Lsp_json.member "message" diagnostic)));
                                   ("source", `String (Lsp_json.text (Lsp_json.member "source" diagnostic)));
                                 ]))
                           (Lsp_session.diagnostics opened.session opened.uri ~seconds:3.)) );
                  ])
              (touch arguments));
      };
      {
        name = "lsp_hover";
        about = "Тип и документация того, что стоит в позиции.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map
                  (fun reply ->
                    `Assoc
                      (("contents", `String (String.trim (markdown (Lsp_json.member "contents" reply))))
                      :: Option.to_list
                           (Option.map
                              (fun range -> ("range", `Assoc (spanned opened.document range)))
                              (Lsp_json.present (Lsp_json.member "range" reply)))))
                  (ask opened.session "hoverProvider" "textDocument/hover" params)));
      };
      {
        name = "lsp_completion";
        about = "Варианты автодополнения в позиции, не больше 100.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, place, params) ->
                Result.map
                  (fun reply ->
                    let kinds =
                      [|
                        "text"; "method"; "function"; "constructor"; "field"; "variable"; "class"; "interface"; "module"; "property"; "unit";
                        "value"; "enum"; "keyword"; "snippet"; "color"; "file"; "reference"; "folder"; "enumMember"; "constant"; "struct";
                        "event"; "operator"; "typeParameter";
                      |]
                    in
                    let before = Lsp_text.before opened.document place in
                    let rec back i =
                      if i = 0 then 0
                      else match before.[i - 1] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '\'' | '$' | '\128' .. '\255' -> back (i - 1) | _ -> i
                    in
                    let start = back (String.length before) in
                    let prefix = String.lowercase_ascii (String.sub before start (String.length before - start)) in
                    let keyed key item =
                      Option.value ~default:(Lsp_json.text (Lsp_json.member "label" item)) (Option.map Lsp_json.text (Lsp_json.present (Lsp_json.member key item)))
                    in
                    let inserted item =
                      let edit = Lsp_json.member "textEdit" item in
                      let text = Lsp_json.text (Lsp_json.member "newText" edit) in
                      Option.fold ~none:(keyed "insertText" item)
                        ~some:(fun range ->
                          let from = Lsp_text.place opened.document (Lsp_json.member "start" range) in
                          let reach = String.length (Lsp_text.before opened.document from) in
                          if from.line <> place.line || reach > String.length before then text
                          else if reach > start then String.sub before start (reach - start) ^ text
                          else
                            let extra = String.sub before reach (start - reach) in
                            if String.starts_with ~prefix:extra text then String.sub text (String.length extra) (String.length text - String.length extra)
                            else text)
                        (Lsp_json.present (Option.value ~default:(Lsp_json.member "insert" edit) (Lsp_json.present (Lsp_json.member "range" edit))))
                    in
                    let items =
                      List.stable_sort
                        (fun a b -> compare (keyed "sortText" a) (keyed "sortText" b))
                        (List.filter
                           (fun item -> String.starts_with ~prefix (String.lowercase_ascii (keyed "filterText" item)))
                           (match reply with `List items -> items | found -> Lsp_json.items (Lsp_json.member "items" found)))
                    in
                    `Assoc
                      [
                        ( "items",
                          `List
                            (List.filteri
                               (fun index _ -> index < 100)
                               (List.map
                                  (fun item ->
                                    `Assoc
                                      [
                                        ("label", `String (String.trim (Lsp_json.text (Lsp_json.member "label" item))));
                                        ("kind", `String (named kinds (Lsp_json.member "kind" item)));
                                        ("detail", `String (Lsp_json.text (Lsp_json.member "detail" item)));
                                        ("insertText", `String (inserted item));
                                      ])
                                  items)) );
                      ])
                  (ask opened.session "completionProvider" "textDocument/completion"
                     (params @ [ ("context", `Assoc [ ("triggerKind", `Int 1) ]) ]))));
      };
      {
        name = "lsp_signature_help";
        about = "Подпись вызываемой функции и текущий параметр.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map
                  (fun reply ->
                    let active = Lsp_json.member "activeParameter" reply in
                    `Assoc
                      [
                        ( "signatures",
                          `List
                            (List.map
                               (fun signature ->
                                 `Assoc
                                   [
                                     ("label", `String (Lsp_json.text (Lsp_json.member "label" signature)));
                                     ("documentation", `String (markdown (Lsp_json.member "documentation" signature)));
                                     ( "activeParameter",
                                       Option.value ~default:active (Lsp_json.present (Lsp_json.member "activeParameter" signature)) );
                                   ])
                               (Lsp_json.items (Lsp_json.member "signatures" reply))) );
                      ])
                  (ask opened.session "signatureHelpProvider" "textDocument/signatureHelp" params)));
      };
      {
        name = "lsp_definition";
        about = "Где определено то, что стоит в позиции.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened) (ask opened.session "definitionProvider" "textDocument/definition" params)));
      };
      {
        name = "lsp_references";
        about = "Все места, где используется то, что стоит в позиции, вместе с определением.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened)
                  (ask opened.session "referencesProvider" "textDocument/references"
                     (params @ [ ("context", `Assoc [ ("includeDeclaration", `Bool true) ]) ]))));
      };
      {
        name = "lsp_document_symbols";
        about = "Оглавление файла: определения с вложенностью.";
        access = Tool.Reads;
        fields = [ path; text ];
        run =
          (fun arguments ->
            Result.bind (touch arguments) (fun opened ->
                Result.map
                  (fun reply ->
                    let rec flatten depth symbol =
                      let start =
                        Lsp_text.place opened.document
                          (Lsp_json.member "start"
                             (Option.value
                                ~default:(Lsp_json.member "range" (Lsp_json.member "location" symbol))
                                (Lsp_json.present (Lsp_json.member "selectionRange" symbol))))
                      in
                      `Assoc
                        [
                          ("name", `String (Lsp_json.text (Lsp_json.member "name" symbol)));
                          ("kind", `String (named symbol_kinds (Lsp_json.member "kind" symbol)));
                          ("line", `Int start.line);
                          ("column", `Int start.column);
                          ("depth", `Int depth);
                        ]
                      :: List.concat_map (flatten (depth + 1)) (Lsp_json.items (Lsp_json.member "children" symbol))
                    in
                    `Assoc [ ("symbols", `List (List.concat_map (flatten 0) (Lsp_json.items reply))) ])
                  (ask opened.session "documentSymbolProvider" "textDocument/documentSymbol" [ identified opened ])));
      };
      {
        name = "lsp_workspace_symbols";
        about = "Определения во всём проекте по части имени.";
        access = Tool.Reads;
        fields = [ Tool.required "query" `String "Часть имени" ];
        run =
          (fun arguments ->
            Result.bind (Tool.needed arguments "query") (fun query ->
                let answers =
                  List.map
                    (fun language ->
                      Result.bind (session language) (fun session ->
                          Result.map
                            (fun reply ->
                              let read = reader session in
                              List.map
                                (fun symbol ->
                                  let location = Lsp_json.member "location" symbol in
                                  let uri = Lsp_json.text (Lsp_json.member "uri" location) in
                                  let start = Lsp_text.place (read uri) (Lsp_json.member "start" (Lsp_json.member "range" location)) in
                                  `Assoc
                                    [
                                      ("name", `String (Lsp_json.text (Lsp_json.member "name" symbol)));
                                      ("kind", `String (named symbol_kinds (Lsp_json.member "kind" symbol)));
                                      ("path", `String (shown uri));
                                      ("line", `Int start.line);
                                      ("column", `Int start.column);
                                    ])
                                (Lsp_json.items reply))
                            (ask session "workspaceSymbolProvider" "workspace/symbol" [ ("query", `String query) ])))
                    (List.filter_map
                       (fun (language, state) ->
                         match !state with
                         | Running _ -> Some language
                         | Idle | Broken _ ->
                             Option.map
                               (fun _ -> language)
                               (List.find_opt (fun marker -> Sys.file_exists (Filename.concat root marker)) (Lsp_language.markers language)))
                       states)
                in
                match List.partition_map (function Ok symbols -> Either.Left symbols | Error reason -> Either.Right reason) answers with
                | [], [] -> Error "Ни один языковой сервер не подходит к проекту: сначала откройте файл"
                | [], reasons -> Error (String.concat "; " reasons)
                | found, _ -> Ok (`Assoc [ ("symbols", `List (List.filteri (fun index _ -> index < 200) (List.concat found))) ])));
      };
      {
        name = "lsp_rename";
        about = "Правки, которые переименуют то, что стоит в позиции; сами правки не применяются.";
        access = Tool.Reads;
        fields = [ path; line; column; Tool.required "newName" `String "Новое имя"; text ];
        run =
          (fun arguments ->
            Result.bind (Tool.needed arguments "newName") (fun name ->
                Result.bind (pointed arguments) (fun (opened, _, params) ->
                    Result.map
                      (fun reply ->
                        let read = reader opened.session in
                        let changed =
                          (match Lsp_json.member "changes" reply with `Assoc changes -> List.map (fun (uri, edits) -> (uri, Lsp_json.items edits)) changes | _ -> [])
                          @ List.filter_map
                              (fun change ->
                                Option.map
                                  (fun uri -> (Lsp_json.text uri, Lsp_json.items (Lsp_json.member "edits" change)))
                                  (Lsp_json.present (Lsp_json.member "uri" (Lsp_json.member "textDocument" change))))
                              (Lsp_json.items (Lsp_json.member "documentChanges" reply))
                        in
                        `Assoc
                          [
                            ( "edits",
                              `List
                                (List.concat_map
                                   (fun (uri, edits) ->
                                     List.map
                                       (fun edit ->
                                         `Assoc
                                           ((("path", `String (shown uri)) :: spanned (read uri) (Lsp_json.member "range" edit))
                                           @ [ ("newText", `String (Lsp_json.text (Lsp_json.member "newText" edit))) ]))
                                       edits)
                                   changed) );
                          ])
                      (ask opened.session "renameProvider" "textDocument/rename" (params @ [ ("newName", `String name) ])))));
      };
      {
        name = "lsp_format";
        about = "Текст файла, отформатированный языковым сервером; файл не меняется.";
        access = Tool.Reads;
        fields = [ path; text ];
        run =
          (fun arguments ->
            Result.bind (touch arguments) (fun opened ->
                Result.map
                  (fun reply -> `Assoc [ ("text", `String (Lsp_text.apply opened.document (Lsp_json.items reply))) ])
                  (ask opened.session "documentFormattingProvider" "textDocument/formatting"
                     [ identified opened; ("options", `Assoc [ ("tabSize", `Int 2); ("insertSpaces", `Bool true) ]) ])));
      };
      {
        name = "lsp_code_actions";
        about = "Быстрые исправления и рефакторинги, доступные в позиции.";
        access = Tool.Reads;
        fields = [ path; line; column; text ];
        run =
          (fun arguments ->
            Result.bind (pointed arguments) (fun (opened, place, _) ->
                let position = Lsp_text.position opened.document place in
                let near =
                  List.filter
                    (fun diagnostic ->
                      let range = Lsp_json.member "range" diagnostic in
                      fst (Lsp_text.coordinates (Lsp_json.member "start" range)) <= place.line - 1
                      && place.line - 1 <= fst (Lsp_text.coordinates (Lsp_json.member "end" range)))
                    (Lsp_session.diagnostics opened.session opened.uri ~seconds:3.)
                in
                Result.map
                  (fun reply ->
                    `Assoc
                      [
                        ( "actions",
                          `List
                            (List.map
                               (fun action ->
                                 `Assoc
                                   [
                                     ("title", `String (Lsp_json.text (Lsp_json.member "title" action)));
                                     ("kind", `String (Lsp_json.text (Lsp_json.member "kind" action)));
                                   ])
                               (Lsp_json.items reply)) );
                      ])
                  (ask opened.session "codeActionProvider" "textDocument/codeAction"
                     [
                       identified opened;
                       ("range", `Assoc [ ("start", position); ("end", position) ]);
                       ("context", `Assoc [ ("diagnostics", `List near); ("triggerKind", `Int 1) ]);
                     ])));
      };
      {
        name = "lsp_status";
        about = "Языковые серверы: какие запущены, какие не установлены.";
        access = Tool.Reads;
        fields = [];
        run =
          (fun _ ->
            Ok
              (`Assoc
                 [
                   ( "servers",
                     `List
                       (List.map
                          (fun (language, state) ->
                            let wanted = Lsp_language.command language in
                            let invocation = match wanted with Lsp_language.Found invocation | Lsp_language.Missing (invocation, _) -> invocation in
                            let phase, note =
                              match (!state, wanted) with
                              | Running running, _ -> (
                                  match Lsp_session.health running with
                                  | Lsp_session.Alive -> ("running", Option.value ~default:"Работает" running.server)
                                  | Lsp_session.Exited why -> ("stopped", why))
                              | (Idle | Broken _), Lsp_language.Missing (_, hint) -> ("missing", hint)
                              | Broken why, Lsp_language.Found _ -> ("stopped", why)
                              | Idle, Lsp_language.Found _ -> ("stopped", "Запустится при первом обращении")
                            in
                            `Assoc
                              [
                                ("language", `String (Lsp_language.name language));
                                ("command", `String (String.concat " " (Filename.basename invocation.program :: invocation.arguments)));
                                ("state", `String phase);
                                ("note", `String note);
                              ])
                          states) );
                 ]));
      };
    ]
  in
  List.map
    (fun (tool : string Tool.t) ->
      {
        tool with
        run =
          (fun arguments ->
            try tool.run arguments with Yojson.Safe.Util.Type_error (reason, _) -> Error ("Неверные аргументы: " ^ reason));
      })
    tools

let servers : (string * (unit -> string Tool.t list)) list = [ ("lsp", lsp) ]
