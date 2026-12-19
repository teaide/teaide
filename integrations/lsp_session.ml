open Jsonkit.Primitives

(** Why a server process is no longer there to answer. *)
type stop =
  | Exited of int  (** The process exited with this code. *)
  | Signalled of int  (** The process got this signal. *)
  | Broke of string  (** Its pipe failed; the system's report. *)
  | Ended  (** Its output stream ended. *)

(** Whether the server process is still there to answer, and if not, why, with the last line it printed to stderr. *)
type health = Alive | Down of { reason : stop; tail : string option }

(** Why a call to a language server failed. *)
type error =
  | Stopped of { server : string; reason : stop; tail : string option }
  | Unstartable of { program : string; report : string }  (** The program did not start; the system's report. *)
  | Refused of { server : string; message : string }  (** The server answered with an error; its message. *)
  | Silent of { server : string; meth : string; seconds : float }  (** No answer to the method in time. *)
  | Unready of { server : string; cause : error; tail : string option }  (** Initialization failed. *)

(** Diagnostics a server published, with the text they were published for. *)
type report = { source : string; found : Derived.Foreign.t list }

(** What a server said about a document's problems: for its text now, or, while it has not answered for that text, the last it published. *)
type published = Current of Derived.Foreign.t list | Earlier of Derived.Foreign.t list

(** What a request waits for: nothing yet, or the server's answer. *)
type awaited = Pending | Answered of (Derived.Foreign.t, string) result

(** A running language server, what the client told it and what a reader thread heard from it. *)
type t = {
  name : string;
  pid : int;
  log : string;
  input : Unix.file_descr;
  output : Unix.file_descr;
  lock : Mutex.t;  (** Guards the mutable fields and the tables. *)
  heard : Condition.t;  (** Broadcast on every message from the server, and five times a second. *)
  writing : Mutex.t;  (** One frame at a time on the server's input, a document's change together with its version. *)
  mutable next : int;
  mutable health : health;
  mutable capabilities : Lsp_json.capabilities;
  mutable server : string option;
  documents : (string, Lsp_document.t) Hashtbl.t;
  diagnostics : (string, report) Hashtbl.t;
  answers : (int, awaited) Hashtbl.t;  (** Requests in flight. *)
  timings : (string, float list) Hashtbl.t;  (** The last answers' round trips per method, in seconds, newest first. *)
}

(** Why a server stopped, as a client reads it. *)
type stopped_code = Exited [@name "exited"] | Signalled [@name "signalled"] | Broken_pipe [@name "broken_pipe"] | Stream_ended [@name "stream_ended"]
[@@deriving to_json] [@@compact_variants]

type reason = {
  code : stopped_code;
  status : int option; [@option] [@drop_default]
  signal : int option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type stopped = { server : string; reason : reason; tail : string option } [@@deriving to_json]
type unstartable = { program : string; report : string } [@@deriving to_json]
type refused = { server : string; message : string } [@@deriving to_json]
type silent = { server : string; meth : string; [@key "method"] seconds : float } [@@deriving to_json]
type unready = { server : string; cause : Derived.Foreign.t; tail : string option } [@@deriving to_json]

let rec failure error =
  let after = Option.fold ~none:"" ~some:(fun line -> " (" ^ line ^ ")") in
  match error with
  | Stopped { server; reason; tail } ->
      let stop, said =
        match reason with
        | Exited code -> ({ code = Exited; status = Some code; signal = None; report = None }, Printf.sprintf "the process exited with code %d" code)
        | Signalled signal -> ({ code = Signalled; status = None; signal = Some signal; report = None }, Printf.sprintf "the process got signal %d" signal)
        | Broke report -> ({ code = Broken_pipe; status = None; signal = None; report = Some report }, report)
        | Ended -> ({ code = Stream_ended; status = None; signal = None; report = None }, "its output ended")
      in
      {
        Tool.code = "server_stopped";
        id = Tool.Described (stopped_to_json { server; reason = stop; tail });
        text = Printf.sprintf "The %s language server stopped: %s%s" server said (after tail);
      }
  | Unstartable { program; report } ->
      {
        Tool.code = "server_unstartable";
        id = Tool.Described (unstartable_to_json { program; report });
        text = Printf.sprintf "Cannot start %s: %s" program report;
      }
  | Refused { server; message } ->
      {
        Tool.code = "server_refused";
        id = Tool.Described (refused_to_json { server; message });
        text = Printf.sprintf "The %s language server: %s" server message;
      }
  | Silent { server; meth; seconds } ->
      {
        Tool.code = "server_timeout";
        id = Tool.Described (silent_to_json { server; meth; seconds });
        text = Printf.sprintf "The %s language server did not answer %s in %.0f s" server meth seconds;
      }
  | Unready { server; cause; tail } ->
      let inner = failure cause in
      {
        Tool.code = "server_unready";
        id = Tool.Described (unready_to_json { server; cause = Derived.Foreign.of_json (Tool.coded inner); tail });
        text = Printf.sprintf "The %s language server did not start: %s%s" server inner.text (after tail);
      }

let tail log =
  match In_channel.with_open_bin log In_channel.input_all with
  | exception Sys_error _ -> None
  | text ->
      Option.map
        (fun line ->
          let line = String.trim line in
          if String.length line > 300 then String.sub line 0 300 ^ "…" else line)
        (List.find_opt (fun line -> String.trim line <> "") (List.rev (String.split_on_char '\n' text)))

let down t reason =
  let tail = tail t.log in
  t.health <- Down { reason; tail };
  Condition.broadcast t.heard;
  `Session (Stopped { server = t.name; reason; tail })

let send t message =
  let body = Yojson.Basic.to_string message in
  let frame = Printf.sprintf "Content-Length: %d\r\n\r\n%s" (String.length body) body in
  match Unix.write_substring t.output frame 0 (String.length frame) with
  | _ -> Ok ()
  | exception Unix.Unix_error (error, _, _) -> Error (Mutex.protect t.lock (fun () -> down t (Broke (Unix.error_message error))))

let notify t meth params = send t (Lsp_json.notification_to_json { jsonrpc = "2.0"; meth; params = Option.map Derived.Foreign.of_json params })

let request ?(seconds = 30.) t meth params =
  Telemetry.Span.run Nested ("lsp.request " ^ meth) [ ("lsp.method", `String meth); ("teaide.lsp.server", `String t.name) ] @@ fun span ->
  Telemetry.Span.outcome span (function
    | `Session (Stopped _) -> "stopped"
    | `Session (Unstartable _) -> "unstartable"
    | `Session (Refused { message; _ }) -> "refused " ^ message
    | `Session (Silent _) -> "silent"
    | `Session (Unready _) -> "unready"
    | _ -> "")
  @@
  let id =
    Mutex.protect t.lock (fun () ->
        let id = t.next in
        t.next <- id + 1;
        Hashtbl.replace t.answers id Pending;
        id)
  in
  let started = Unix.gettimeofday () in
  let deadline = started +. seconds in
  let settled =
    Result.bind
      (Mutex.protect t.writing (fun () -> send t (Lsp_json.request_to_json { jsonrpc = "2.0"; id; meth; params = Derived.Foreign.of_json params })))
      (fun () ->
        Mutex.protect t.lock (fun () ->
            let rec wait () =
              match (Hashtbl.find_opt t.answers id, t.health) with
              | Some (Answered result), _ -> Result.map_error (fun message -> `Session (Refused { server = t.name; message })) result
              | (Some Pending | None), Down { reason; tail } -> Error (`Session (Stopped { server = t.name; reason; tail }))
              | (Some Pending | None), Alive when Unix.gettimeofday () >= deadline -> Error (`Session (Silent { server = t.name; meth; seconds }))
              | (Some Pending | None), Alive ->
                  Condition.wait t.heard t.lock;
                  wait ()
            in
            wait ()))
  in
  Mutex.protect t.lock (fun () ->
      Hashtbl.remove t.answers id;
      match settled with
      | Ok _ ->
          let earlier = Option.value ~default:[] (Hashtbl.find_opt t.timings meth) in
          Hashtbl.replace t.timings meth (List.filteri (fun index _ -> index < 50) ((Unix.gettimeofday () -. started) :: earlier))
      | Error _ -> ());
  (match settled with
  | Error (`Session (Silent _)) -> ignore (Mutex.protect t.writing (fun () -> notify t "$/cancelRequest" (Some (Lsp_json.canceled_to_json { id }))))
  | Ok _ | Error _ -> ());
  settled

let stop t =
  ignore (Mutex.protect t.writing (fun () -> notify t "exit" None));
  List.iter (fun descriptor -> try Unix.close descriptor with Unix.Unix_error _ -> ()) [ t.output; t.input ];
  (try Unix.kill t.pid Sys.sigterm with Unix.Unix_error _ -> ());
  (try ignore (Unix.waitpid [ Unix.WNOHANG ] t.pid) with Unix.Unix_error _ -> ());
  try Sys.remove t.log with Sys_error _ -> ()

let start ~root ~name ~options ~settings (invocation : Lsp_language.invocation) =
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
      lock = Mutex.create ();
      heard = Condition.create ();
      writing = Mutex.create ();
      next = 1;
      health = Alive;
      capabilities = Lsp_json.unknown;
      server = None;
      documents = Hashtbl.create 16;
      diagnostics = Hashtbl.create 16;
      answers = Hashtbl.create 16;
      timings = Hashtbl.create 16;
    }
  with
  | exception Unix.Unix_error (error, _, _) ->
      Error (`Session (Unstartable { program = invocation.program; report = Unix.error_message error }))
  | t -> (
      let listen () =
        let unread = Buffer.create 65536 and chunk = Bytes.create 65536 in
        let framed () =
          let rec header i = if i + 4 > Buffer.length unread then None else if Buffer.sub unread i 4 = "\r\n\r\n" then Some i else header (i + 1) in
          Option.bind (header 0) (fun finish ->
              let length =
                List.find_map
                  (fun line ->
                    match String.split_on_char ':' line with
                    | [ key; value ] when String.lowercase_ascii (String.trim key) = "content-length" -> int_of_string_opt (String.trim value)
                    | _ -> None)
                  (String.split_on_char '\n' (Buffer.sub unread 0 finish))
              in
              let start = finish + 4 in
              let size = Option.value ~default:0 length in
              if Buffer.length unread < start + size then None
              else
                let body = Buffer.sub unread start size and rest = Buffer.sub unread (start + size) (Buffer.length unread - start - size) in
                Buffer.clear unread;
                Buffer.add_string unread rest;
                Some
                  (match Yojson.Basic.from_string body with
                  | exception Yojson.Json_error _ -> Error (`Derived Derived.Misshapen)
                  | json -> Derived.Foreign.read Lsp_json.message_of_json (Foreign json)))
        in
        let heard message =
          match message with
          | Error (`Derived _) -> ()
          | Ok ({ meth = Some "textDocument/publishDiagnostics"; id = None; params; _ } : Lsp_json.message) ->
              Option.iter
                (fun ({ uri; version; diagnostics } : Lsp_json.published) ->
                  Option.iter
                    (fun held ->
                      if Option.value ~default:held.Lsp_document.version version = held.version then
                        Hashtbl.replace t.diagnostics uri { source = held.Lsp_document.text.Lsp_text.text; found = diagnostics })
                    (Hashtbl.find_opt t.documents uri))
                (Option.bind params (fun params -> Result.to_option (Derived.Foreign.read Lsp_json.published_of_json params)))
          | Ok { meth = Some meth; id = Some (Foreign (`Int _ | `String _) as id); params; _ } ->
              let result =
                match meth with
                | "workspace/configuration" ->
                    let { Lsp_json.items } =
                      Option.fold ~none:{ Lsp_json.items = [] }
                        ~some:(fun params -> Result.value ~default:{ Lsp_json.items = [] } (Derived.Foreign.read Lsp_json.configuration_of_json params))
                        params
                    in
                    list_to_json unit_to_json (List.map ignore items)
                | "workspace/applyEdit" -> Lsp_json.applied_to_json { applied = false }
                | _ -> unit_to_json ()
              in
              ignore
                (Thread.create
                   (fun () ->
                     Mutex.protect t.writing (fun () ->
                         ignore (send t (Lsp_json.answer_to_json { jsonrpc = "2.0"; id; result = Derived.Foreign.of_json result }))))
                   ())
          | Ok { meth = None; id = Some (Foreign (`Int id)); result; error; _ } when Hashtbl.mem t.answers id ->
              Hashtbl.replace t.answers id
                (Answered
                   (Option.fold
                      ~none:(Ok (Option.value ~default:(Derived.Foreign.Foreign `Null) result))
                      ~some:(fun error ->
                        Error
                          (Result.fold ~ok:(fun ({ message } : Lsp_json.failed) -> message)
                             ~error:(fun (`Derived _) -> Yojson.Basic.to_string (Derived.Foreign.to_json error))
                             (Derived.Foreign.read Lsp_json.failed_of_json error)))
                      error))
          | Ok _ -> ()
        in
        let rec loop () =
          match Unix.select [ t.input ] [] [] 0.2 with
          | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop ()
          | exception Unix.Unix_error (error, _, _) -> ignore (Mutex.protect t.lock (fun () -> down t (Broke (Unix.error_message error))))
          | [], _, _ ->
              Mutex.protect t.lock (fun () -> Condition.broadcast t.heard);
              loop ()
          | _ -> (
              match Unix.read t.input chunk 0 (Bytes.length chunk) with
              | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop ()
              | exception Unix.Unix_error (error, _, _) -> ignore (Mutex.protect t.lock (fun () -> down t (Broke (Unix.error_message error))))
              | 0 -> ignore (Mutex.protect t.lock (fun () -> down t Ended))
              | count ->
                  Buffer.add_subbytes unread chunk 0 count;
                  Mutex.protect t.lock (fun () ->
                      let rec drained () = Option.iter (fun message -> heard message; drained ()) (framed ()) in
                      drained ();
                      Condition.broadcast t.heard);
                  loop ())
        in
        loop ()
      in
      ignore (Thread.create listen ());
      let uri = Lsp_uri.of_path root in
      let capabilities =
        Yojson.Basic.from_string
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
              "typeDefinition": {"linkSupport": true},
              "implementation": {"linkSupport": true},
              "documentHighlight": {},
              "callHierarchy": {},
              "typeHierarchy": {},
              "inlayHint": {},
              "semanticTokens": {
                "requests": {"range": true, "full": true},
                "tokenTypes": ["namespace", "type", "class", "enum", "interface", "struct", "typeParameter", "parameter", "variable", "property", "enumMember", "event", "function", "method", "macro", "keyword", "modifier", "comment", "string", "number", "regexp", "operator", "decorator"],
                "tokenModifiers": ["declaration", "definition", "readonly", "static", "deprecated", "abstract", "async", "modification", "documentation", "defaultLibrary"],
                "formats": ["relative"],
                "overlappingTokenSupport": false,
                "multilineTokenSupport": false
              },
              "rename": {"prepareSupport": false},
              "codeAction": {"codeActionLiteralSupport": {"codeActionKind": {"valueSet": ["", "quickfix", "refactor", "refactor.extract", "refactor.inline", "refactor.rewrite", "source", "source.organizeImports"]}}}
            }
          }|json}
      in
      match
        request ~seconds:120. t "initialize"
          (Lsp_json.initialize_to_json
             {
               process_id = Unix.getpid ();
               client_info = { name = "teaide"; version = "0.1" };
               root_path = root;
               root_uri = uri;
               workspace_folders = [ { uri; name = Filename.basename root } ];
               capabilities = Derived.Foreign.of_json capabilities;
               initialization_options = Option.map Derived.Foreign.of_json options;
             })
      with
      | Ok reply ->
          let ({ capabilities; server_info } : Lsp_json.initialized) =
            Result.value ~default:{ capabilities = Lsp_json.unknown; server_info = None } (Derived.Foreign.read Lsp_json.initialized_of_json reply)
          in
          t.capabilities <- capabilities;
          t.server <-
            Option.bind server_info (fun info ->
                Result.to_option
                  (Result.map
                     (fun ({ name; version } : Lsp_json.server_info) -> String.concat " " (name :: Option.to_list version))
                     (Derived.Foreign.read Lsp_json.server_info_of_json info)));
          Result.map
            (fun () -> t)
            (Mutex.protect t.writing (fun () ->
                 Result.bind (notify t "initialized" (Some (Derived.Empty.to_json Derived.Empty.Empty))) (fun () ->
                     Option.fold ~none:(Ok ())
                       ~some:(fun given -> notify t "workspace/didChangeConfiguration" (Some (Lsp_json.configured_to_json { settings = Derived.Foreign.of_json given })))
                       settings)))
      | Error (`Session cause) ->
          let tail = tail log in
          stop t;
          Error (`Session (Unready { server = name; cause; tail })))

let health t =
  Mutex.protect t.lock (fun () ->
      (match t.health with
      | Down _ -> ()
      | Alive -> (
          match Unix.waitpid [ Unix.WNOHANG ] t.pid with
          | 0, _ -> ()
          | _, Unix.WEXITED code -> ignore (down t (Exited code))
          | _, (Unix.WSIGNALED signal | Unix.WSTOPPED signal) -> ignore (down t (Signalled signal))
          | exception Unix.Unix_error _ -> ()));
      t.health)

let diagnostics t uri ~seconds =
  let fresh () =
    Option.bind (Hashtbl.find_opt t.documents uri) (fun held ->
        Option.bind (Hashtbl.find_opt t.diagnostics uri) (fun report -> if report.source = held.Lsp_document.text.Lsp_text.text then Some report.found else None))
  in
  let deadline = Unix.gettimeofday () +. seconds in
  Mutex.protect t.lock (fun () ->
      let rec wait until =
        match (fresh (), t.health) with
        | Some found, _ -> Some found
        | None, Down _ -> None
        | None, Alive when Unix.gettimeofday () >= until -> None
        | None, Alive ->
            Condition.wait t.heard t.lock;
            wait until
      in
      let rec linger until =
        match t.health with
        | Alive when Unix.gettimeofday () < until ->
            Condition.wait t.heard t.lock;
            linger until
        | Alive | Down _ -> ()
      in
      let settle = Option.fold ~none:0.4 ~some:(fun _ -> 0.) (fresh ()) in
      Option.fold
        ~none:(Earlier (Option.fold ~none:[] ~some:(fun report -> report.found) (Hashtbl.find_opt t.diagnostics uri)))
        ~some:(fun found ->
          linger (Float.min deadline (Unix.gettimeofday () +. settle));
          Current (Option.value ~default:found (fresh ())))
        (wait deadline))

let sync t ~uri ~language ~revision text =
  Mutex.protect t.writing (fun () ->
      let step = Lsp_document.step (Mutex.protect t.lock (fun () -> Hashtbl.find_opt t.documents uri)) revision text in
      let held = Lsp_document.held step in
      Mutex.protect t.lock (fun () -> Hashtbl.replace t.documents uri held);
      Result.map
        (fun () -> held.text)
        (match step with
        | Kept _ -> Ok ()
        | Changed { before; after } ->
            notify t "textDocument/didChange"
              (Some
                 (Lsp_json.changed_to_json
                    {
                      text_document = { uri; version = after.version };
                      content_changes =
                        [
                          (match t.capabilities.sync with
                          | Some Incremental -> Lsp_text.changed before text
                          | Some Whole | None -> { range = None; text });
                        ];
                    }))
        | Opened opened ->
            notify t "textDocument/didOpen" (Some (Lsp_json.opened_to_json { text_document = { uri; language_id = language; version = opened.version; text } }))))

let release t ~uri ~stamp =
  Mutex.protect t.writing (fun () ->
      match Lsp_document.release (Mutex.protect t.lock (fun () -> Hashtbl.find_opt t.documents uri)) stamp with
      | Closed ->
          Mutex.protect t.lock (fun () -> Hashtbl.remove t.documents uri);
          notify t "textDocument/didClose" (Some (Lsp_json.documented_to_json { text_document = { uri } }))
      | Untouched -> Ok ())

let forget t ~uri =
  Mutex.protect t.writing (fun () ->
      match Mutex.protect t.lock (fun () -> Hashtbl.find_opt t.documents uri) with
      | Some { holder = Disk; _ } ->
          Mutex.protect t.lock (fun () -> Hashtbl.remove t.documents uri);
          notify t "textDocument/didClose" (Some (Lsp_json.documented_to_json { text_document = { uri } }))
      | Some { holder = Editor _; _ } | None -> Ok ())

let text t uri = Mutex.protect t.lock (fun () -> Option.map (fun held -> held.Lsp_document.text) (Hashtbl.find_opt t.documents uri))

let timings t = Mutex.protect t.lock (fun () -> Hashtbl.fold (fun meth taken found -> (meth, taken) :: found) t.timings [])
