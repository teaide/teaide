(** Where a language's server is in its life. *)
type state = Idle | Running of Lsp_session.t | Broken of Lsp_session.error

(** Why an lsp call failed. *)
type error =
  | Unsupported of { server : string; meth : string }  (** The server lacks the capability for this method. *)
  | No_file of string  (** No file at the path, and no text was given. *)
  | No_server_fits  (** No language server fits the project yet. *)
  | Unknown_direction of string  (** A hierarchy direction the tool does not know. *)
  | Every_server_failed of
      [ `Tool of Tool.failure | `Files of Files.error | `Language of Lsp_language.error | `Session of Lsp_session.error | `Lsp of error ] list

(** A file as its language server holds it after a tool touched it. *)
type opened = { session : Lsp_session.t; uri : string; document : Lsp_text.t }

let ask (session : Lsp_session.t) capability meth params =
  match Lsp_json.member capability session.capabilities with
  | `Null | `Bool false -> Error (`Lsp (Unsupported { server = session.name; meth }))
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
  let guards = List.map (fun language -> (language, Mutex.create ())) Lsp_language.all in
  let session language =
    Mutex.protect (List.assoc language guards) @@ fun () ->
    let state = List.assoc language states in
    let launch () =
      match Lsp_language.command ~root language with
      | Lsp_language.Absent { absence; _ } -> Error (`Language (Lsp_language.Unavailable { language; absence }))
      | Lsp_language.Found invocation -> (
          match Lsp_session.start ~root ~name:(Lsp_language.name language) ~options:(Lsp_language.options language) ~settings:(Lsp_language.settings language) invocation with
          | Ok started ->
              state := Running started;
              Ok started
          | Error (`Session error) ->
              state := Broken error;
              Error (`Session error))
    in
    match !state with
    | Running running -> (
        match Lsp_session.health running with
        | Lsp_session.Alive -> Ok running
        | Lsp_session.Down _ ->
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
  let toolchain = Toolchain.detect root in
  let located path =
    Result.fold (Files.inside path)
      ~ok:(fun inside -> Ok (Filename.concat root inside))
      ~error:(fun refused -> Option.to_result ~none:refused (Option.bind (Result.to_option toolchain) (fun found -> Toolchain.holds found path)))
  in
  let touch arguments =
    Result.bind (By_fields.argument arguments "path") (fun path ->
        Result.bind (located path) (fun file ->
        Result.bind (Lsp_language.of_path path) (fun (language, id) ->
            Result.bind
              (match By_fields.text arguments "text" with
              | Some text -> Ok text
              | None -> (
                  match In_channel.with_open_bin file In_channel.input_all with
                  | exception Sys_error _ -> Error (`Lsp (No_file path))
                  | text -> Ok text))
              (fun text ->
                Result.bind (session language) (fun session ->
                    let uri = Lsp_uri.of_path file in
                    Result.map (fun document -> { session; uri; document }) (Lsp_session.sync session ~uri ~language:id
                         ~revision:
                           (match By_fields.text arguments "reading" with
                           | Some "review" -> Lsp_document.Reviewing
                           | Some _ | None ->
                               Option.fold ~none:Lsp_document.Unstamped
                                 ~some:(fun stamp -> Lsp_document.Stamped stamp)
                                 (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member "revision" arguments)))
                         text))))))
  in
  let identified opened = ("textDocument", `Assoc [ ("uri", `String opened.uri) ]) in
  let pointed arguments =
    let number key = Result.map_error (fun failure -> `Tool failure) (By_fields.given_number arguments key) in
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
                 `Assoc
                   ([
                      ("path", `String (shown uri));
                      ("line", `Int start.line);
                      ("column", `Int start.column);
                      ("text", `String (Lsp_text.line (read uri) start.line));
                    ]
                   @ Option.fold ~none:[]
                       ~some:(fun origin ->
                         let first = Lsp_text.place opened.document (Lsp_json.member "start" origin)
                         and last = Lsp_text.place opened.document (Lsp_json.member "end" origin) in
                         [
                           ( "origin",
                             `Assoc
                               [
                                 ("line", `Int first.line);
                                 ("column", `Int first.column);
                                 ("endLine", `Int last.line);
                                 ("endColumn", `Int last.column);
                               ] );
                         ])
                       (Lsp_json.present (Lsp_json.member "originSelectionRange" link))))
               (match reply with `List links -> links | `Null -> [] | link -> [ link ])) );
      ]
  in
  let flattened read edit =
    let changed =
      (match Lsp_json.member "changes" edit with `Assoc changes -> List.map (fun (uri, edits) -> (uri, Lsp_json.items edits)) changes | _ -> [])
      @ List.filter_map
          (fun change ->
            Option.map
              (fun uri -> (Lsp_json.text uri, Lsp_json.items (Lsp_json.member "edits" change)))
              (Lsp_json.present (Lsp_json.member "uri" (Lsp_json.member "textDocument" change))))
          (Lsp_json.items (Lsp_json.member "documentChanges" edit))
    in
    `List
      (List.concat_map
         (fun (uri, edits) ->
           List.map
             (fun edit ->
               `Assoc
                 ((("path", `String (shown uri)) :: spanned (read uri) (Lsp_json.member "range" edit))
                 @ [ ("newText", `String (Lsp_json.text (Lsp_json.member "newText" edit))) ]))
             edits)
         changed)
  in
  let path = By_fields.required "path" `String "Path from the project root"
  and line = By_fields.required "line" `Integer "Line, from 1"
  and column = By_fields.required "column" `Integer "Column in characters, from 1"
  and text = By_fields.optional "text" `String "The file's current unsaved text; without it the file on disk is read"
  and revision = By_fields.optional "revision" `Integer "The editor's stamp for that text; an older stamp never replaces a newer text"
  and reading =
    By_fields.optional "reading" (`Choice [ "review" ])
      "review: the text is a change under review; it answers this call, and an editor holding the file keeps it"
  and from_line = By_fields.optional "fromLine" `Integer "First line to cover, from 1; the whole file by default"
  and to_line = By_fields.optional "toLine" `Integer "Last line to cover" in
  let spanning opened arguments =
    let lines = Array.length opened.document.Lsp_text.starts in
    let first = max 1 (By_fields.number arguments "fromLine" ~default:1) and last = min lines (By_fields.number arguments "toLine" ~default:lines) in
    `Assoc
      [
        ("start", Lsp_text.position opened.document { line = first; column = 1 });
        ("end", Lsp_text.position opened.document { line = last; column = String.length (Lsp_text.line opened.document last) + 1 });
      ]
  in
  let described read item =
    let uri = Lsp_json.text (Lsp_json.member "uri" item) in
    let start =
      Lsp_text.place (read uri)
        (Lsp_json.member "start" (Option.value ~default:(Lsp_json.member "range" item) (Lsp_json.present (Lsp_json.member "selectionRange" item))))
    in
    [
      ("name", `String (Lsp_json.text (Lsp_json.member "name" item)));
      ("kind", `String (named symbol_kinds (Lsp_json.member "kind" item)));
      ("detail", `String (Lsp_json.text (Lsp_json.member "detail" item)));
      ("path", `String (shown uri));
      ("line", `Int start.line);
      ("column", `Int start.column);
    ]
  in
  let outlined document reply =
    let rec flatten depth symbol =
      if String.starts_with ~prefix:"__ppx" (Lsp_json.text (Lsp_json.member "name" symbol)) then []
      else
      let start =
        Lsp_text.place document
          (Lsp_json.member "start"
             (Option.value
                ~default:(Lsp_json.member "range" (Lsp_json.member "location" symbol))
                (Lsp_json.present (Lsp_json.member "selectionRange" symbol))))
      in
      let finish =
        Lsp_text.place document
          (Lsp_json.member "end"
             (Option.value
                ~default:(Lsp_json.member "range" (Lsp_json.member "location" symbol))
                (Lsp_json.present (Lsp_json.member "range" symbol))))
      in
      `Assoc
        [
          ("name", `String (Lsp_json.text (Lsp_json.member "name" symbol)));
          ("kind", `String (named symbol_kinds (Lsp_json.member "kind" symbol)));
          ("detail", `String (Lsp_json.text (Lsp_json.member "detail" symbol)));
          ("line", `Int start.line);
          ("column", `Int start.column);
          ("endLine", `Int finish.line);
          ("endColumn", `Int finish.column);
          ("depth", `Int depth);
        ]
      :: List.concat_map (flatten (depth + 1)) (Lsp_json.items (Lsp_json.member "children" symbol))
    in
    List.concat_map (flatten 0) (Lsp_json.items reply)
  in
  let rec failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Language error -> Lsp_language.failure error
    | `Session error -> Lsp_session.failure error
    | `Lsp (Unsupported { server; meth }) ->
        {
          Tool.code = "unsupported";
          id = `Assoc [ ("server", `String server); ("method", `String meth) ];
          text = Printf.sprintf "The %s language server cannot do %s" server meth;
        }
    | `Lsp (No_file path) -> { Tool.code = "no_file"; id = `String path; text = "No file " ^ path }
    | `Lsp (Unknown_direction given) -> { Tool.code = "unknown_direction"; id = `String given; text = "No direction " ^ given }
    | `Lsp No_server_fits ->
        { Tool.code = "no_server_fits"; id = `Null; text = "No language server fits the project yet: open a file first" }
    | `Lsp (Every_server_failed errors) ->
        let failures = List.map failure errors in
        {
          Tool.code = "every_server_failed";
          id = `List (List.map Tool.coded failures);
          text = String.concat "; " (List.map (fun (failed : Tool.failure) -> failed.text) failures);
        }
  in
  let tools =
    [
      {
        By_fields.name = "lsp_diagnostics";
        about =
          "The language server's errors and warnings for a file; state is pending, with the last ones it published, while it has not \
           answered for this text yet.";
        access = Tool.Reads;
        fields = [ path; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.map
              (fun opened ->
                let state, found =
                  match Lsp_session.diagnostics opened.session opened.uri ~seconds:3. with
                  | Current found -> ("fresh", found)
                  | Earlier found -> ("pending", found)
                in
                `Assoc
                  [
                    ("state", `String state);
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
                           found) );
                  ])
              (touch arguments)));
      };
      {
        name = "lsp_hover";
        about = "The type and documentation of what stands at the position.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map
                  (fun reply ->
                    `Assoc
                      (("contents", `String (String.trim (markdown (Lsp_json.member "contents" reply))))
                      :: Option.to_list
                           (Option.map
                              (fun range -> ("range", `Assoc (spanned opened.document range)))
                              (Lsp_json.present (Lsp_json.member "range" reply)))))
                  (ask opened.session "hoverProvider" "textDocument/hover" params))));
      };
      {
        name = "lsp_completion";
        about = "Completions at the position, at most 100; list is incomplete when more matched or the server wants to be asked again as you type.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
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
                        ( "list",
                          `String
                            (match (Lsp_json.member "isIncomplete" reply, List.length items > 100) with
                            | `Bool true, _ | _, true -> "incomplete"
                            | _, false -> "complete") );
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
                     (params @ [ ("context", `Assoc [ ("triggerKind", `Int 1) ]) ])))));
      };
      {
        name = "lsp_signature_help";
        about = "The signature of the called function and the current parameter.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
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
                  (ask opened.session "signatureHelpProvider" "textDocument/signatureHelp" params))));
      };
      {
        name = "lsp_definition";
        about = "Where what stands at the position is defined.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened) (ask opened.session "definitionProvider" "textDocument/definition" params))));
      };
      {
        name = "lsp_references";
        about = "Every place that uses what stands at the position, with its definition.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened)
                  (ask opened.session "referencesProvider" "textDocument/references"
                     (params @ [ ("context", `Assoc [ ("includeDeclaration", `Bool true) ]) ])))));
      };
      {
        name = "lsp_document_symbols";
        about = "The file's outline: its definitions in order, each with its depth and the range it spans.";
        access = Tool.Reads;
        fields = [ path; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (touch arguments) (fun opened ->
                Result.map
                  (fun reply -> `Assoc [ ("symbols", `List (outlined opened.document reply)) ])
                  (ask opened.session "documentSymbolProvider" "textDocument/documentSymbol" [ identified opened ]))));
      };
      {
        name = "lsp_file_symbols";
        about =
          "The definitions of up to 100 files at once, for the code index: each file's symbols (name, kind, detail, line, \
           depth) and the server that read them, or why none did. Only a server that runs, or one installed for its \
           language (not through npx), reads a file; a file this call opened is closed again.";
        access = Tool.Reads;
        fields = [ By_fields.required "paths" `Strings "Paths from the project root, at most 100" ];
        run =
          (fun arguments ->
            let skipped path code = `Assoc [ ("path", `String path); ("skipped", `String code) ] in
            let read path =
              match Lsp_language.of_path path with
              | Error _ -> skipped path "no_language"
              | Ok (language, _) -> (
                  let state = List.assoc language states in
                  let startable =
                    match (!state, Lsp_language.command ~root language) with
                    | Running _, _ -> `Serves
                    | Idle, Lsp_language.Found { program; _ } when Filename.basename program <> "npx" -> `Serves
                    | Idle, (Lsp_language.Found _ | Lsp_language.Absent _) | Broken _, _ -> `Declines
                  in
                  match (startable, located path) with
                  | `Declines, _ -> skipped path "no_server"
                  | `Serves, Error _ -> skipped path "outside"
                  | `Serves, Ok file -> (
                      let uri = Lsp_uri.of_path file in
                      let held = match !state with Running running -> Lsp_session.text running uri | Idle | Broken _ -> None in
                      match touch (`Assoc [ ("path", `String path) ]) with
                      | Error wrong -> skipped path (failure wrong).code
                      | Ok opened ->
                          let answer = ask opened.session "documentSymbolProvider" "textDocument/documentSymbol" [ identified opened ] in
                          ignore (Option.fold ~none:(Lsp_session.forget opened.session ~uri:opened.uri) ~some:(fun _ -> Ok ()) held);
                          let server = Option.fold ~none:(Lsp_language.name language) ~some:(fun named -> List.hd (String.split_on_char ' ' named)) opened.session.server in
                          Result.fold
                            ~ok:(fun reply ->
                              `Assoc [ ("path", `String path); ("server", `String server); ("symbols", `List (outlined opened.document reply)) ])
                            ~error:(fun wrong -> skipped path (failure wrong).code)
                            answer))
            in
            Ok
              (`Assoc
                 [
                   ( "files",
                     `List
                       (List.map read
                          (List.filteri (fun at _ -> at < 100) (List.filter_map (function `String path -> Some path | _ -> None) (Lsp_json.items (Lsp_json.member "paths" arguments))))) );
                 ]));
      };
      {
        name = "lsp_workspace_symbols";
        about = "Definitions across the project by part of their name.";
        access = Tool.Reads;
        fields = [ By_fields.required "query" `String "Part of the name" ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (By_fields.argument arguments "query") (fun query ->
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
                | [], [] -> Error (`Lsp No_server_fits)
                | [], errors -> Error (`Lsp (Every_server_failed errors))
                | found, _ -> Ok (`Assoc [ ("symbols", `List (List.filteri (fun index _ -> index < 200) (List.concat found))) ]))));
      };
      {
        name = "lsp_rename";
        about = "The edits that would rename what stands at the position; the edits are not applied.";
        access = Tool.Reads;
        fields = [ path; line; column; By_fields.required "newName" `String "The new name"; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (By_fields.argument arguments "newName") (fun name ->
                Result.bind (pointed arguments) (fun (opened, _, params) ->
                    Result.map
                      (fun reply -> `Assoc [ ("edits", flattened (reader opened.session) reply) ])
                      (ask opened.session "renameProvider" "textDocument/rename" (params @ [ ("newName", `String name) ]))))));
      };
      {
        name = "lsp_format";
        about = "The file's text as the language server formats it; the file is not changed.";
        access = Tool.Reads;
        fields = [ path; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (touch arguments) (fun opened ->
                Result.map
                  (fun reply -> `Assoc [ ("text", `String (Lsp_text.apply opened.document (Lsp_json.items reply))) ])
                  (ask opened.session "documentFormattingProvider" "textDocument/formatting"
                     [ identified opened; ("options", `Assoc [ ("tabSize", `Int 2); ("insertSpaces", `Bool true) ]) ]))));
      };
      {
        name = "lsp_code_actions";
        about = "Quick fixes and refactorings available at the position, with the edits of those that carry them.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, place, _) ->
                let position = Lsp_text.position opened.document place in
                let near =
                  List.filter
                    (fun diagnostic ->
                      let range = Lsp_json.member "range" diagnostic in
                      fst (Lsp_text.coordinates (Lsp_json.member "start" range)) <= place.line - 1
                      && place.line - 1 <= fst (Lsp_text.coordinates (Lsp_json.member "end" range)))
                    (match Lsp_session.diagnostics opened.session opened.uri ~seconds:3. with Current found | Earlier found -> found)
                in
                Result.map
                  (fun reply ->
                    let read = reader opened.session in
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
                                     ("edits", flattened read (Lsp_json.member "edit" action));
                                   ])
                               (Lsp_json.items reply)) );
                      ])
                  (ask opened.session "codeActionProvider" "textDocument/codeAction"
                     [
                       identified opened;
                       ("range", `Assoc [ ("start", position); ("end", position) ]);
                       ("context", `Assoc [ ("diagnostics", `List near); ("triggerKind", `Int 1) ]);
                     ]))));
      };
      {
        name = "lsp_type_definition";
        about = "Where the type of what stands at the position is defined.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened) (ask opened.session "typeDefinitionProvider" "textDocument/typeDefinition" params))));
      };
      {
        name = "lsp_implementation";
        about = "The implementations of the interface, abstract member or type at the position.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map (locations opened) (ask opened.session "implementationProvider" "textDocument/implementation" params))));
      };
      {
        name = "lsp_document_highlight";
        about = "The occurrences in the file of the symbol at the position; kind is read, write or text.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                Result.map
                  (fun reply ->
                    `Assoc
                      [
                        ( "highlights",
                          `List
                            (List.map
                               (fun highlight ->
                                 `Assoc
                                   (spanned opened.document (Lsp_json.member "range" highlight)
                                   @ [
                                       ( "kind",
                                         `String
                                           (match Lsp_json.number (Lsp_json.member "kind" highlight) with
                                           | Some 2 -> "read"
                                           | Some 3 -> "write"
                                           | _ -> "text") );
                                     ]))
                               (Lsp_json.items reply)) );
                      ])
                  (ask opened.session "documentHighlightProvider" "textDocument/documentHighlight" params))));
      };
      {
        name = "lsp_inlay_hints";
        about =
          "Hints the language server shows inside the code, inferred types and parameter names, each at the place it goes; kind is type, \
           parameter or other.";
        access = Tool.Reads;
        fields = [ path; text; revision; from_line; to_line ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (touch arguments) (fun opened ->
                Result.map
                  (fun reply ->
                    `Assoc
                      [
                        ( "hints",
                          `List
                            (List.map
                               (fun hint ->
                                 let place = Lsp_text.place opened.document (Lsp_json.member "position" hint) in
                                 let label =
                                   match Lsp_json.member "label" hint with
                                   | `List parts -> String.concat "" (List.map (fun part -> Lsp_json.text (Lsp_json.member "value" part)) parts)
                                   | given -> Lsp_json.text given
                                 in
                                 let padded key = match Lsp_json.member key hint with `Bool true -> " " | _ -> "" in
                                 `Assoc
                                   [
                                     ("line", `Int place.line);
                                     ("column", `Int place.column);
                                     ("label", `String (padded "paddingLeft" ^ label ^ padded "paddingRight"));
                                     ( "kind",
                                       `String
                                         (match Lsp_json.number (Lsp_json.member "kind" hint) with
                                         | Some 1 -> "type"
                                         | Some 2 -> "parameter"
                                         | _ -> "other") );
                                   ])
                               (Lsp_json.items reply)) );
                      ])
                  (ask opened.session "inlayHintProvider" "textDocument/inlayHint" [ identified opened; ("range", spanning opened arguments) ]))));
      };
      {
        name = "lsp_semantic_tokens";
        about =
          "What the language server knows each name to be, for highlighting: its type (class, function, parameter, property…) and \
           modifiers (readonly, declaration…), with its line and columns.";
        access = Tool.Reads;
        fields = [ path; text; revision; from_line; to_line ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (touch arguments) (fun opened ->
                let provider = Lsp_json.member "semanticTokensProvider" opened.session.capabilities in
                let legend key = Array.of_list (List.map Lsp_json.text (Lsp_json.items (Lsp_json.member key (Lsp_json.member "legend" provider)))) in
                let types = legend "tokenTypes" and modifiers = legend "tokenModifiers" in
                let first = By_fields.number arguments "fromLine" ~default:1 and last = By_fields.number arguments "toLine" ~default:max_int in
                Result.map
                  (fun reply ->
                    let rec decoded row character found = function
                      | delta_line :: delta_start :: length :: kind :: bits :: rest ->
                          let row = row + delta_line in
                          let character = if delta_line = 0 then character + delta_start else delta_start in
                          let at offset = Lsp_text.place opened.document (`Assoc [ ("line", `Int row); ("character", `Int offset) ]) in
                          decoded row character
                            (if row + 1 < first || row + 1 > last then found
                             else
                               `Assoc
                                 [
                                   ("line", `Int (row + 1));
                                   ("column", `Int (at character).column);
                                   ("endColumn", `Int (at (character + length)).column);
                                   ("type", `String (if kind >= 0 && kind < Array.length types then types.(kind) else ""));
                                   ( "modifiers",
                                     `List
                                       (List.filter_map
                                          (fun index -> if bits land (1 lsl index) <> 0 then Some (`String modifiers.(index)) else None)
                                          (List.init (Array.length modifiers) Fun.id)) );
                                 ]
                               :: found)
                            rest
                      | _ -> List.rev found
                    in
                    `Assoc [ ("tokens", `List (decoded 0 0 [] (List.filter_map Lsp_json.number (Lsp_json.items (Lsp_json.member "data" reply))))) ])
                  (match Lsp_json.member "range" provider with
                  | `Bool true | `Assoc _ ->
                      ask opened.session "semanticTokensProvider" "textDocument/semanticTokens/range"
                        [ identified opened; ("range", spanning opened arguments) ]
                  | _ -> ask opened.session "semanticTokensProvider" "textDocument/semanticTokens/full" [ identified opened ]))));
      };
      {
        name = "lsp_call_hierarchy";
        about =
          "The function at the position and its callers (incoming, the default) or the functions it calls (outgoing), each with where it \
           is defined and where the calls are.";
        access = Tool.Reads;
        fields = [ path; line; column; By_fields.optional "direction" (`Choice [ "incoming"; "outgoing" ]) "incoming or outgoing"; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind
              (match By_fields.text arguments "direction" with
              | None | Some "incoming" -> Ok `Incoming
              | Some "outgoing" -> Ok `Outgoing
              | Some other -> Error (`Lsp (Unknown_direction other)))
              (fun direction ->
                Result.bind (pointed arguments) (fun (opened, _, params) ->
                    Result.bind (ask opened.session "callHierarchyProvider" "textDocument/prepareCallHierarchy" params) (fun prepared ->
                        let read = reader opened.session in
                        Option.fold
                          ~none:(Ok (`Assoc [ ("item", `Null); ("calls", `List []) ]))
                          ~some:(fun item ->
                            let meth, side =
                              match direction with
                              | `Incoming -> ("callHierarchy/incomingCalls", "from")
                              | `Outgoing -> ("callHierarchy/outgoingCalls", "to")
                            in
                            Result.map
                              (fun reply ->
                                `Assoc
                                  [
                                    ("item", `Assoc (described read item));
                                    ( "calls",
                                      `List
                                        (List.map
                                           (fun call ->
                                             let other = Lsp_json.member side call in
                                             let file =
                                               read (Lsp_json.text (Lsp_json.member "uri" (match direction with `Incoming -> other | `Outgoing -> item)))
                                             in
                                             `Assoc
                                               (described read other
                                               @ [
                                                   ( "at",
                                                     `List
                                                       (List.map
                                                          (fun range ->
                                                            let start = Lsp_text.place file (Lsp_json.member "start" range) in
                                                            `Assoc [ ("line", `Int start.line); ("column", `Int start.column) ])
                                                          (Lsp_json.items (Lsp_json.member "fromRanges" call))) );
                                                 ]))
                                           (Lsp_json.items reply)) );
                                  ])
                              (Lsp_session.request opened.session meth (`Assoc [ ("item", item) ])))
                          (List.nth_opt (Lsp_json.items prepared) 0))))));
      };
      {
        name = "lsp_type_hierarchy";
        about = "The type at the position and its supertypes (the default) or subtypes, each with where it is defined.";
        access = Tool.Reads;
        fields = [ path; line; column; By_fields.optional "direction" (`Choice [ "supertypes"; "subtypes" ]) "supertypes or subtypes"; text; revision ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind
              (match By_fields.text arguments "direction" with
              | None | Some "supertypes" -> Ok "typeHierarchy/supertypes"
              | Some "subtypes" -> Ok "typeHierarchy/subtypes"
              | Some other -> Error (`Lsp (Unknown_direction other)))
              (fun meth ->
                Result.bind (pointed arguments) (fun (opened, _, params) ->
                    Result.bind (ask opened.session "typeHierarchyProvider" "textDocument/prepareTypeHierarchy" params) (fun prepared ->
                        let read = reader opened.session in
                        Option.fold
                          ~none:(Ok (`Assoc [ ("item", `Null); ("types", `List []) ]))
                          ~some:(fun item ->
                            Result.map
                              (fun reply ->
                                `Assoc
                                  [
                                    ("item", `Assoc (described read item));
                                    ("types", `List (List.map (fun other -> `Assoc (described read other)) (Lsp_json.items reply)));
                                  ])
                              (Lsp_session.request opened.session meth (`Assoc [ ("item", item) ])))
                          (List.nth_opt (Lsp_json.items prepared) 0))))));
      };
      {
        name = "lsp_switch_file";
        about =
          "The file's counterparts, such as an OCaml implementation's interface and back (.ml and .mli): what the language server \
           names, else the files beside it with the paired extension; state is exists or missing.";
        access = Tool.Reads;
        fields = [ path ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (By_fields.argument arguments "path") (fun path ->
                Result.map
                  (fun file ->
                    let paired =
                      List.concat_map
                        (fun (from, into) -> if Filename.check_suffix file from then [ Filename.chop_suffix file from ^ into ] else [])
                        [ (".ml", ".mli"); (".mli", ".ml"); (".re", ".rei"); (".rei", ".re"); (".c", ".h"); (".h", ".c"); (".cpp", ".hpp"); (".hpp", ".cpp") ]
                    in
                    let named =
                      Result.fold ~error:(fun _ -> paired)
                        ~ok:(fun opened ->
                          match Lsp_json.member "handleSwitchImplIntf" (Lsp_json.member "ocamllsp" (Lsp_json.member "experimental" opened.session.capabilities)) with
                          | `Bool true ->
                              Result.fold ~error:(fun _ -> paired)
                                ~ok:(fun reply -> List.filter_map (fun uri -> Lsp_uri.to_path (Lsp_json.text uri)) (Lsp_json.items reply))
                                (Lsp_session.request opened.session "ocamllsp/switchImplIntf" (`List [ `String opened.uri ]))
                          | _ -> paired)
                        (touch arguments)
                    in
                    `Assoc
                      [
                        ( "paths",
                          `List
                            (List.map
                               (fun found ->
                                 `Assoc
                                   [
                                     ("path", `String (shown (Lsp_uri.of_path found)));
                                     ("state", `String (if Sys.file_exists found then "exists" else "missing"));
                                   ])
                               (List.sort_uniq compare (List.filter (fun found -> found <> file) named))) );
                      ])
                  (located path))));
      };
      {
        name = "lsp_type_enclosing";
        about =
          "The types of the expressions around the position, innermost first, each with the range it spans (OCaml's \
           ocamllsp/typeEnclosing); at most eight.";
        access = Tool.Reads;
        fields = [ path; line; column; text; revision; reading ];
        run =
          (fun arguments -> Result.map_error failure (
            Result.bind (pointed arguments) (fun (opened, _, params) ->
                match Lsp_json.member "handleTypeEnclosing" (Lsp_json.member "ocamllsp" (Lsp_json.member "experimental" opened.session.capabilities)) with
                | `Bool true ->
                    let asked index =
                      Lsp_session.request opened.session "ocamllsp/typeEnclosing"
                        (`Assoc [ ("uri", `String opened.uri); ("at", List.assoc "position" params); ("index", `Int index); ("verbosity", `Int 0) ])
                    in
                    Result.bind (asked 0) (fun first ->
                        let ranges = List.filteri (fun index _ -> index < 8) (Lsp_json.items (Lsp_json.member "enclosings" first)) in
                        Result.map
                          (fun typed ->
                            `Assoc
                              [
                                ( "enclosings",
                                  `List
                                    (List.rev
                                       (List.fold_left
                                          (fun kept found -> match kept with previous :: _ when previous = found -> kept | _ -> found :: kept)
                                          []
                                          (List.map2 (fun range kind -> `Assoc (("type", `String kind) :: spanned opened.document range)) ranges typed))) );
                              ])
                          (List.fold_right
                             (fun index rest ->
                               Result.bind rest (fun rest ->
                                   Result.map
                                     (fun reply -> Lsp_json.text (Lsp_json.member "type" reply) :: rest)
                                     (if index = 0 then Ok first else asked index)))
                             (List.init (List.length ranges) Fun.id)
                             (Ok [])))
                | _ -> Error (`Lsp (Unsupported { server = opened.session.name; meth = "ocamllsp/typeEnclosing" })))));
      };
      {
        name = "lsp_sync";
        about =
          "Hands an editor's buffer to the file's language server before a request about another file, so that the request sees \
           it; an older stamp than the server holds changes nothing.";
        access = Tool.Reads;
        fields = [ path; By_fields.required "text" `String "The file's current unsaved text"; revision ];
        run = (fun arguments -> Result.map_error failure (Result.map (fun opened -> `Assoc [ ("path", `String (shown opened.uri)) ]) (touch arguments)));
      };
      {
        name = "lsp_release";
        about = "An editor no longer holds the file: its language server drops the buffer and reads the file on disk again.";
        access = Tool.Reads;
        fields = [ path; By_fields.required "revision" `Integer "The stamp when the editor let go; a buffer stamped later stays" ];
        run =
          (fun arguments ->
            Result.map_error failure
              (Result.bind (By_fields.argument arguments "path") (fun path ->
                   Result.bind (Result.map_error (fun failure -> `Tool failure) (By_fields.given_number arguments "revision")) (fun stamp ->
                       Result.bind (located path) (fun file ->
                           Result.bind (Lsp_language.of_path path) (fun (language, _) ->
                               Result.map
                                 (fun () -> `Assoc [ ("path", `String path) ])
                                 (match !(List.assoc language states) with
                                 | Running session -> Lsp_session.release session ~uri:(Lsp_uri.of_path file) ~stamp
                                 | Idle | Broken _ -> Ok ())))))));
      };
      {
        name = "lsp_status";
        about = "Language servers: which run (with their version and round trips per method), which are not installed, and the project's toolchain.";
        access = Tool.Reads;
        fields = [];
        run =
          (fun _ -> Result.map_error failure (
            Ok
              (`Assoc
                 [
                   ( "servers",
                     `List
                       (List.map
                          (fun (language, state) ->
                            let wanted = Lsp_language.command ~root language in
                            let invocation =
                              match wanted with Lsp_language.Found invocation | Lsp_language.Absent { wanted = invocation; _ } -> invocation
                            in
                            let stopped error = [ ("reason", (Tool.coded (Lsp_session.failure error) :> Yojson.Safe.t)) ] in
                            let phase, details =
                              match (!state, wanted) with
                              | Running running, _ -> (
                                  match Lsp_session.health running with
                                  | Lsp_session.Alive ->
                                      ("running", [ ("server", Option.fold ~none:`Null ~some:(fun server -> `String server) running.server) ])
                                  | Lsp_session.Down { reason; tail } ->
                                      ("stopped", stopped (Lsp_session.Stopped { server = running.name; reason; tail })))
                              | (Idle | Broken _), Lsp_language.Absent { absence; _ } -> ("missing", Lsp_language.described absence)
                              | Broken error, Lsp_language.Found _ -> ("stopped", stopped error)
                              | Idle, Lsp_language.Found _ -> ("idle", [])
                            in
                            let latency =
                              match !state with
                              | Running running ->
                                  [
                                    ( "latency",
                                      `List
                                        (List.map
                                           (fun (meth, taken) ->
                                             let sorted = Array.of_list (List.sort compare taken) in
                                             let at share = sorted.(min (Array.length sorted - 1) (int_of_float (share *. float_of_int (Array.length sorted)))) in
                                             let ms seconds = `Int (int_of_float (Float.round (seconds *. 1000.))) in
                                             `Assoc
                                               [
                                                 ("method", `String meth);
                                                 ("count", `Int (Array.length sorted));
                                                 ("medianMs", ms (at 0.5));
                                                 ("p95Ms", ms (at 0.95));
                                                 ("lastMs", ms (List.hd taken));
                                               ])
                                           (List.sort compare (List.filter (fun (_, taken) -> taken <> []) (Lsp_session.timings running)))) );
                                  ]
                              | Idle | Broken _ -> []
                            in
                            `Assoc
                              ([
                                 ("language", `String (Lsp_language.name language));
                                 ("command", `String (String.concat " " (Filename.basename invocation.program :: invocation.arguments)));
                                 ("path", `String invocation.program);
                                 ("state", `String phase);
                               ]
                              @ details @ latency))
                          states) );
                   ( "toolchain",
                     Result.fold
                       ~ok:(fun (found : Toolchain.t) ->
                         `Assoc
                           [
                             ("source", (Toolchain.source_to_json found.source :> Yojson.Safe.t));
                             ("prefix", Option.fold ~none:`Null ~some:(fun prefix -> `String prefix) found.prefix);
                           ])
                       ~error:(fun (`Toolchain error) -> `Assoc [ ("problem", Toolchain.json_of_error error) ])
                       toolchain );
                 ])));
      };
    ]
  in
  List.map
    (fun (tool : By_fields.t) ->
      {
        tool with
        run =
          (fun arguments ->
            try tool.run arguments
            with Yojson.Safe.Util.Type_error (report, _) ->
              Error { Tool.code = "mistyped_arguments"; id = `String report; text = "Wrong arguments: " ^ report });
      })
    tools

let servers : (string * (unit -> By_fields.t list)) list = [ ("lsp", lsp) ]
