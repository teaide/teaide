(** Whether the server process is still there to answer. *)
type health = Alive | Exited of string

(** A document the server holds: the version last sent and its text. *)
type document = { version : int; text : Lsp_text.t }

(** Diagnostics a server published, with the text they were published for. *)
type report = { source : string; found : Yojson.Safe.t list }

(** A running language server and what the client told it and heard from it. *)
type t = {
  name : string;
  pid : int;
  log : string;
  input : Unix.file_descr;
  output : Unix.file_descr;
  unread : Buffer.t;
  mutable next : int;
  mutable health : health;
  mutable capabilities : Yojson.Safe.t;
  mutable server : string option;
  documents : (string, document) Hashtbl.t;
  diagnostics : (string, report) Hashtbl.t;
}

let tail log =
  match In_channel.with_open_bin log In_channel.input_all with
  | exception Sys_error _ -> ""
  | text ->
      Option.fold ~none:""
        ~some:(fun line ->
          let line = String.trim line in
          " (" ^ (if String.length line > 300 then String.sub line 0 300 ^ "…" else line) ^ ")")
        (List.find_opt (fun line -> String.trim line <> "") (List.rev (String.split_on_char '\n' text)))

let stopped t reason =
  let why = reason ^ tail t.log in
  t.health <- Exited why;
  Printf.sprintf "Языковой сервер %s остановился: %s" t.name why

let send t message =
  let body = Yojson.Safe.to_string message in
  let frame = Printf.sprintf "Content-Length: %d\r\n\r\n%s" (String.length body) body in
  match Unix.write_substring t.output frame 0 (String.length frame) with
  | _ -> Ok ()
  | exception Unix.Unix_error (error, _, _) -> Error (stopped t (Unix.error_message error))

let notify t meth params =
  send t
    (`Assoc
       ([ ("jsonrpc", `String "2.0"); ("method", `String meth) ] @ Option.to_list (Option.map (fun given -> ("params", given)) (Lsp_json.present params))))

let pump t ~deadline =
  let framed () =
    let rec header i =
      if i + 4 > Buffer.length t.unread then None else if Buffer.sub t.unread i 4 = "\r\n\r\n" then Some i else header (i + 1)
    in
    Option.bind (header 0) (fun finish ->
        let length =
          List.find_map
            (fun line ->
              match String.split_on_char ':' line with
              | [ key; value ] when String.lowercase_ascii (String.trim key) = "content-length" -> int_of_string_opt (String.trim value)
              | _ -> None)
            (String.split_on_char '\n' (Buffer.sub t.unread 0 finish))
        in
        let start = finish + 4 in
        let size = Option.value ~default:0 length in
        if Buffer.length t.unread < start + size then None
        else
          let body = Buffer.sub t.unread start size and rest = Buffer.sub t.unread (start + size) (Buffer.length t.unread - start - size) in
          Buffer.clear t.unread;
          Buffer.add_string t.unread rest;
          Some (match Yojson.Safe.from_string body with exception Yojson.Json_error _ -> `Null | message -> message))
  in
  let chunk = Bytes.create 65536 in
  let rec next () =
    match framed () with
    | Some message -> `Message message
    | None -> (
        match Unix.select [ t.input ] [] [] (Float.max 0. (deadline -. Unix.gettimeofday ())) with
        | exception Unix.Unix_error (Unix.EINTR, _, _) -> next ()
        | exception Unix.Unix_error (error, _, _) -> `Closed (Unix.error_message error)
        | [], _, _ -> `Timeout
        | _ -> (
            match Unix.read t.input chunk 0 (Bytes.length chunk) with
            | exception Unix.Unix_error (error, _, _) -> `Closed (Unix.error_message error)
            | 0 -> `Closed "поток закрыт"
            | count ->
                Buffer.add_subbytes t.unread chunk 0 count;
                next ()))
  in
  match next () with
  | `Timeout -> `Timeout
  | `Closed reason -> `Closed (stopped t reason)
  | `Message message -> (
      let params = Lsp_json.member "params" message in
      match (Lsp_json.member "method" message, Lsp_json.member "id" message) with
      | `String "textDocument/publishDiagnostics", `Null ->
          let uri = Lsp_json.text (Lsp_json.member "uri" params) in
          Option.iter
            (fun held ->
              if Option.value ~default:held.version (Lsp_json.number (Lsp_json.member "version" params)) = held.version then
                Hashtbl.replace t.diagnostics uri
                  { source = held.text.Lsp_text.text; found = Lsp_json.items (Lsp_json.member "diagnostics" params) })
            (Hashtbl.find_opt t.documents uri);
          `Handled
      | `String meth, ((`Int _ | `String _) as id) ->
          let result =
            match meth with
            | "workspace/configuration" ->
                `List (List.map (fun _ -> `Null) (Lsp_json.items (Lsp_json.member "items" params)))
            | "workspace/applyEdit" -> `Assoc [ ("applied", `Bool false) ]
            | _ -> `Null
          in
          ignore (send t (`Assoc [ ("jsonrpc", `String "2.0"); ("id", id); ("result", result) ]));
          `Handled
      | `Null, `Int id ->
          `Response
            ( id,
              match Lsp_json.member "error" message with
              | `Null -> Ok (Lsp_json.member "result" message)
              | error -> Error (match Lsp_json.member "message" error with `String text -> text | _ -> Yojson.Safe.to_string error) )
      | _ -> `Handled)

let rec drain t deadline = match pump t ~deadline with `Timeout | `Closed _ -> () | `Response _ | `Handled -> drain t deadline

let request ?(seconds = 30.) t meth params =
  let id = t.next in
  t.next <- id + 1;
  drain t 0.;
  Result.bind
    (send t (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int id); ("method", `String meth); ("params", params) ]))
    (fun () ->
      let deadline = Unix.gettimeofday () +. seconds in
      let rec wait () =
        match pump t ~deadline with
        | `Response (answered, result) when answered = id -> Result.map_error (fun reason -> Printf.sprintf "Языковой сервер %s: %s" t.name reason) result
        | `Response _ | `Handled -> wait ()
        | `Closed reason -> Error reason
        | `Timeout ->
            ignore (notify t "$/cancelRequest" (`Assoc [ ("id", `Int id) ]));
            Error (Printf.sprintf "Языковой сервер %s не ответил на %s за %.0f с" t.name meth seconds)
      in
      wait ())

let stop t =
  ignore (notify t "exit" `Null);
  List.iter (fun descriptor -> try Unix.close descriptor with Unix.Unix_error _ -> ()) [ t.output; t.input ];
  (try Unix.kill t.pid Sys.sigterm with Unix.Unix_error _ -> ());
  (try ignore (Unix.waitpid [ Unix.WNOHANG ] t.pid) with Unix.Unix_error _ -> ());
  try Sys.remove t.log with Sys_error _ -> ()

let start ~root ~name (invocation : Lsp_language.invocation) =
  let log = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-lsp-%s-%d.log" name (Unix.getpid ())) in
  match
    let server_reads, client_writes = Unix.pipe ~cloexec:true () and client_reads, server_writes = Unix.pipe ~cloexec:true () in
    let errors = Unix.openfile log [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o644 in
    let pid =
      Unix.create_process invocation.program (Array.of_list (invocation.program :: invocation.arguments)) server_reads server_writes errors
    in
    List.iter Unix.close [ server_reads; server_writes; errors ];
    {
      name;
      pid;
      log;
      input = client_reads;
      output = client_writes;
      unread = Buffer.create 65536;
      next = 1;
      health = Alive;
      capabilities = `Null;
      server = None;
      documents = Hashtbl.create 16;
      diagnostics = Hashtbl.create 16;
    }
  with
  | exception Unix.Unix_error (error, _, _) ->
      Error (Printf.sprintf "Не удалось запустить %s: %s" invocation.program (Unix.error_message error))
  | t -> (
      let uri = Lsp_uri.of_path root in
      let capabilities =
        Yojson.Safe.from_string
          {json|{
            "general": {"positionEncodings": ["utf-16"]},
            "window": {"workDoneProgress": false},
            "workspace": {"configuration": true, "workspaceFolders": true, "symbol": {}, "workspaceEdit": {"documentChanges": true}},
            "textDocument": {
              "synchronization": {"didSave": false},
              "publishDiagnostics": {"versionSupport": true},
              "hover": {"contentFormat": ["markdown", "plaintext"]},
              "completion": {"completionItem": {"snippetSupport": false, "documentationFormat": ["markdown", "plaintext"]}, "contextSupport": true},
              "signatureHelp": {"signatureInformation": {"documentationFormat": ["markdown", "plaintext"], "parameterInformation": {"labelOffsetSupport": true}, "activeParameterSupport": true}},
              "definition": {"linkSupport": true},
              "references": {},
              "documentSymbol": {"hierarchicalDocumentSymbolSupport": true},
              "formatting": {},
              "rename": {"prepareSupport": false},
              "codeAction": {"codeActionLiteralSupport": {"codeActionKind": {"valueSet": ["", "quickfix", "refactor", "refactor.extract", "refactor.inline", "refactor.rewrite", "source", "source.organizeImports"]}}}
            }
          }|json}
      in
      match
        request ~seconds:120. t "initialize"
          (`Assoc
             [
               ("processId", `Int (Unix.getpid ()));
               ("clientInfo", `Assoc [ ("name", `String "teaide"); ("version", `String "0.1") ]);
               ("rootPath", `String root);
               ("rootUri", `String uri);
               ("workspaceFolders", `List [ `Assoc [ ("uri", `String uri); ("name", `String (Filename.basename root)) ] ]);
               ("capabilities", capabilities);
             ])
      with
      | Ok reply ->
          t.capabilities <- Lsp_json.member "capabilities" reply;
          t.server <-
            Option.map
              (fun name -> String.concat " " (Lsp_json.text name :: Option.to_list (Option.map Lsp_json.text (Lsp_json.present (Lsp_json.member "version" (Lsp_json.member "serverInfo" reply))))))
              (Lsp_json.present (Lsp_json.member "name" (Lsp_json.member "serverInfo" reply)));
          Result.map (fun () -> t) (notify t "initialized" (`Assoc []))
      | Error reason ->
          let why = reason ^ tail log in
          stop t;
          Error why)

let health t =
  (match t.health with
  | Exited _ -> ()
  | Alive -> (
      match Unix.waitpid [ Unix.WNOHANG ] t.pid with
      | 0, _ -> ()
      | _, Unix.WEXITED code -> ignore (stopped t (Printf.sprintf "процесс завершился с кодом %d" code))
      | _, (Unix.WSIGNALED signal | Unix.WSTOPPED signal) -> ignore (stopped t (Printf.sprintf "процесс получил сигнал %d" signal))
      | exception Unix.Unix_error _ -> ()));
  t.health

let diagnostics t uri ~seconds =
  let fresh () =
    Option.bind (Hashtbl.find_opt t.documents uri) (fun held ->
        Option.bind (Hashtbl.find_opt t.diagnostics uri) (fun report ->
            if report.source = held.text.Lsp_text.text then Some report.found else None))
  in
  let deadline = Unix.gettimeofday () +. seconds in
  let settle = Option.fold ~none:0.4 ~some:(fun _ -> 0.) (fresh ()) in
  let rec wait () =
    match fresh () with
    | Some _ as found -> found
    | None -> ( match pump t ~deadline with `Timeout | `Closed _ -> None | `Response _ | `Handled -> wait ())
  in
  Option.fold ~none:[]
    ~some:(fun found ->
      drain t (Float.min deadline (Unix.gettimeofday () +. settle));
      Option.value ~default:found (fresh ()))
    (wait ())

let sync t ~uri ~language text =
  let fresh = Lsp_text.of_string text in
  let change version message params =
    Hashtbl.replace t.documents uri { version; text = fresh };
    Result.map (fun () -> fresh) (notify t message params)
  in
  match Hashtbl.find_opt t.documents uri with
  | Some held when held.text.Lsp_text.text = text -> Ok held.text
  | Some held ->
      change (held.version + 1) "textDocument/didChange"
        (`Assoc
           [
             ("textDocument", `Assoc [ ("uri", `String uri); ("version", `Int (held.version + 1)) ]);
             ("contentChanges", `List [ `Assoc [ ("text", `String text) ] ]);
           ])
  | None ->
      Result.map
        (fun fresh ->
          ignore (diagnostics t uri ~seconds:3.);
          fresh)
        (change 1 "textDocument/didOpen"
           (`Assoc
              [
                ( "textDocument",
                  `Assoc [ ("uri", `String uri); ("languageId", `String language); ("version", `Int 1); ("text", `String text) ] );
              ]))

let text t uri = Option.map (fun held -> held.text) (Hashtbl.find_opt t.documents uri)
