open Lwt.Syntax

type steer = string -> (unit, string) result Lwt.t
type operation = Prompt of { text : string; images : string list } | Review_working_tree

let turn ~cwd ~model ~effort ~tools ~operation ~heard ~control =
  let obj fields = `Assoc fields and str value = `String value in
  let field key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let string key json = Yojson.Safe.Util.to_string_option (field key json) in
  let input ?(images = []) text = `List (obj [ ("type", str "text"); ("text", str text) ] :: List.map (fun path -> obj [ ("type", str "localImage"); ("path", str path) ]) images) in
  let process = Lwt_process.open_process ~cwd ("codex", [| "codex"; "app-server" |]) in
  let request_id = ref 0 in
  let requests = Hashtbl.create 4 in
  let write_lock = Lwt_mutex.create () in
  let write fields = Lwt_mutex.with_lock write_lock (fun () -> Lwt_io.write_line process#stdin (Yojson.Safe.to_string (obj fields))) in
  let request method_ params =
    incr request_id;
    let id = !request_id in
    let result, receive = Lwt.task () in
    Hashtbl.add requests id (method_, result, receive);
    let* () = write [ ("method", str method_); ("id", `Int id); ("params", params) ] in
    result
  in
  let thread = ref None and native_turn = ref None in
  let answer = ref Streaming.Reply.empty in
  let messages = Hashtbl.create 4 in
  let finished, finish = Lwt.task () in
  let emit event =
    answer := Streaming.Reply.heard !answer event;
    heard event
  in
  let settle outcome =
    match Lwt.state finished with
    | Sleep ->
        control None;
        Lwt.wakeup_later finish outcome
    | Return _ | Fail _ -> ()
  in
  let in_turn params =
    match (!thread, !native_turn) with
    | Some thread, Some turn ->
        string "threadId" params = Some thread
        && Option.value ~default:turn (string "turnId" params) = turn
    | _ -> false
  in
  let notified method_ params =
    match method_ with
    | "turn/started" when string "threadId" params = !thread && Option.is_none !native_turn ->
        native_turn := string "id" (field "turn" params)
    | "item/agentMessage/delta" when in_turn params -> (
        match (string "itemId" params, string "delta" params) with
        | Some id, Some delta ->
            let buffer = Option.value ~default:(Buffer.create 128) (Hashtbl.find_opt messages id) in
            Hashtbl.replace messages id buffer;
            Buffer.add_string buffer delta;
            emit (Message (Buffer.contents buffer))
        | _ -> ())
    | "item/completed" when in_turn params ->
        let item = field "item" params in
        (match string "type" item with
        | Some "agentMessage" -> Option.iter (fun text -> emit (Message text)) (string "text" item)
        | Some "exitedReviewMode" -> Option.iter (fun text -> emit (Message text)) (string "review" item)
        | Some "commandExecution" -> emit (Other item)
        | _ -> ())
    | "item/started" when in_turn params -> (
        match string "type" (field "item" params) with
        | Some "commandExecution" -> emit (Tool { name = "command_execution"; input = `Null })
        | Some "mcpToolCall" -> emit (Tool { name = "mcp_tool_call"; input = `Null })
        | Some "webSearch" -> emit (Tool { name = "web_search"; input = `Null })
        | _ -> ())
    | "thread/tokenUsage/updated" when in_turn params ->
        let usage = field "total" (field "tokenUsage" params) in
        let count key = Option.value ~default:0 (Yojson.Safe.Util.to_int_option (field key usage)) in
        let cached = count "cachedInputTokens" in
        emit (Usage { Llm.input = max 0 (count "inputTokens" - cached); cached; output = count "outputTokens"; written = 0 })
    | "turn/completed" when in_turn params ->
        let turn = field "turn" params in
        if string "id" turn = !native_turn then (
          match string "status" turn with
          | Some "completed" ->
              emit (Stopped "end_turn");
              settle (Ok !answer)
          | Some _ | None ->
              settle (Error (Option.value ~default:"Codex did not complete its turn." (string "message" (field "error" turn)))))
    | _ -> ()
  in
  let rec read () =
    let* line = Lwt_io.read_line_opt process#stdout in
    match line with
    | None -> Lwt.return_error "The Codex app server closed before the turn finished."
    | Some line ->
        let* () =
          match Yojson.Safe.from_string line with
          | exception Yojson.Json_error _ -> Lwt.return_unit
          | json -> (
              match (field "id" json, string "method" json) with
              | `Int id, None ->
                  Option.iter
                    (fun (method_, pending, resolve) ->
                      Hashtbl.remove requests id;
                      let result =
                        match field "error" json with
                        | `Null ->
                            let result = field "result" json in
                            (match method_ with
                            | "thread/start" -> thread := string "id" (field "thread" result)
                            | "turn/start" | "review/start" -> native_turn := string "id" (field "turn" result)
                            | _ -> ());
                            Ok result
                        | error -> Error (Option.value ~default:"Codex rejected the request." (string "message" error))
                      in
                      (match Lwt.state pending with Sleep -> Lwt.wakeup_later resolve result | _ -> ()))
                    (Hashtbl.find_opt requests id);
                  Lwt.return_unit
              | `Null, Some method_ ->
                  notified method_ (field "params" json);
                  Lwt.return_unit
              | id, Some _ ->
                  write [ ("id", id); ("error", obj [ ("code", `Int (-32601)); ("message", str "This operation is unavailable in a read-only TeaIDE question.") ]) ]
              | _ -> Lwt.return_unit)
        in
        read ()
  in
  let ( let*? ) promise run = Lwt.bind promise (function Ok value -> run value | Error _ as error -> Lwt.return error) in
  let run () =
    let*? _ = request "initialize" (obj [ ("clientInfo", obj [ ("name", str "teaide"); ("title", str "TeaIDE"); ("version", str "1") ]) ]) in
    let* () = write [ ("method", str "initialized") ] in
    let*? opened =
      request "thread/start"
        (obj
           [
             ("cwd", str cwd);
             ("model", str model);
             ("approvalPolicy", str "never");
             ("sandbox", str "read-only");
             ("ephemeral", `Bool true);
             ( "config",
               obj
                 [
                   ("web_search", str "disabled");
                   ( "mcp_servers",
                     obj
                       (Option.fold ~none:[]
                          ~some:(fun (command, args) ->
                            [
                              ( "teaide",
                                obj
                                  [
                                    ("command", str command);
                                    ("args", `List (List.map str args));
                                    ("startup_timeout_sec", `Int 30);
                                    ("tool_timeout_sec", `Int 3600);
                                  ] );
                            ])
                          tools) );
                 ] );
           ])
    in
    let*? thread_id = Lwt.return (Option.to_result ~none:"Codex did not identify its thread." (string "id" (field "thread" opened))) in
    thread := Some thread_id;
    let*? started =
      match operation with
      | Prompt { text; images } -> request "turn/start" (obj [ ("threadId", str thread_id); ("input", input ~images text); ("effort", str effort) ])
      | Review_working_tree ->
          request "review/start" (obj [ ("threadId", str thread_id); ("delivery", str "inline"); ("target", obj [ ("type", str "uncommittedChanges") ]) ])
    in
    let*? turn_id = Lwt.return (Option.to_result ~none:"Codex did not identify its turn." (string "id" (field "turn" started))) in
    native_turn := Some turn_id;
    (match operation with
    | Review_working_tree -> ()
    | Prompt _ -> control
      (Some
         (fun text ->
           Lwt.catch
             (fun () ->
               let*? response = request "turn/steer" (obj [ ("threadId", str thread_id); ("expectedTurnId", str turn_id); ("input", input text) ]) in
               Lwt.return
                 (match string "turnId" response with
                 | Some accepted when accepted = turn_id -> Ok ()
                 | _ -> Error "Codex did not confirm the correction for the active turn."))
             (fun exn -> Lwt.return_error (Printexc.to_string exn)))));
    finished
  in
  Lwt.finalize
    (fun () -> Lwt.pick [ read (); run () ])
    (fun () ->
      control None;
      Hashtbl.iter
        (fun _ (_, pending, wake) ->
          match Lwt.state pending with
          | Sleep -> Lwt.wakeup_later wake (Error "The Codex turn has ended.")
          | _ -> ())
        requests;
      Hashtbl.clear requests;
      process#terminate;
      Lwt.catch (fun () -> Lwt.map ignore process#close) (fun _ -> Lwt.return_unit))
