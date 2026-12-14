open Lwt.Syntax

type steer = string -> (unit, string) result Lwt.t
type operation = Prompt of { text : string; images : string list } | Review_working_tree
type kept = Kept | Ephemeral
type thread = Fresh of kept | Resumed of string | Forked of { parent : string; through : string }
type settings = { cwd : string; model : string; effort : string; tools : (string * string list) option }
type turned = { reply : Streaming.Reply.t; thread : string; turn : string }

(** Whether the wire is open, or why it closed. *)
type standing = Open | Gone of string

type t = {
  wire : Wire.t;
  requests : (int, string * (Yojson.Safe.t, string) result Lwt.u) Hashtbl.t;
  mutable next : int;
  loaded : (string, unit) Hashtbl.t;
  mutable listener : string -> Yojson.Safe.t -> unit;  (** The running turn's ear for notifications. *)
  mutable closing : string -> unit;  (** The running turn's ear for the wire closing. *)
  mutable standing : standing;
}

let field key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let string key json = Yojson.Safe.Util.to_string_option (field key json)
let obj fields = `Assoc fields
let str value = `String value

let request t method_ params =
  match t.standing with
  | Gone reason -> Lwt.return_error reason
  | Open ->
      t.next <- t.next + 1;
      let id = t.next in
      let result, resolve = Lwt.wait () in
      Hashtbl.replace t.requests id (method_, resolve);
      Lwt.catch
        (fun () ->
          let* () = Wire.send t.wire (obj [ ("method", str method_); ("id", `Int id); ("params", params) ]) in
          result)
        (fun problem ->
          Hashtbl.remove t.requests id;
          Lwt.return_error (match problem with Failure report -> report | problem -> Printexc.to_string problem))

let opened wire =
  let t =
    { wire; requests = Hashtbl.create 8; next = 0; loaded = Hashtbl.create 4; listener = (fun _ _ -> ()); closing = ignore; standing = Open }
  in
  let rec read () =
    let* line = Wire.receive wire in
    match line with
    | None ->
        let reason = "The Codex app server closed." in
        t.standing <- Gone reason;
        Hashtbl.iter (fun _ (_, resolve) -> Lwt.wakeup_later resolve (Error reason)) t.requests;
        Hashtbl.reset t.requests;
        t.closing reason;
        Lwt.return_unit
    | Some json ->
        let* () =
          match (field "id" json, string "method" json) with
          | `Int id, None ->
              Option.iter
                (fun (_, resolve) ->
                  Hashtbl.remove t.requests id;
                  Lwt.wakeup_later resolve
                    (match field "error" json with
                    | `Null -> Ok (field "result" json)
                    | error -> Error (Option.value ~default:"Codex rejected the request." (string "message" error))))
                (Hashtbl.find_opt t.requests id);
              Lwt.return_unit
          | `Null, Some method_ ->
              t.listener method_ (field "params" json);
              Lwt.return_unit
          | id, Some _ ->
              Lwt.catch
                (fun () ->
                  Wire.send wire
                    (obj [ ("id", id); ("error", obj [ ("code", `Int (-32601)); ("message", str "Codex's own tools are not TeaIDE's; nothing native may change the project.") ]) ]))
                (fun _ -> Lwt.return_unit)
          | _ -> Lwt.return_unit
        in
        read ()
  in
  Lwt.async read;
  let* initialized = request t "initialize" (obj [ ("clientInfo", obj [ ("name", str "teaide"); ("title", str "TeaIDE"); ("version", str "1") ]) ]) in
  match initialized with
  | Error _ as error -> Lwt.return error
  | Ok _ ->
      Lwt.catch
        (fun () -> Lwt.map (fun () -> Ok t) (Wire.send wire (obj [ ("method", str "initialized") ])))
        (fun problem -> Lwt.return_error (Printexc.to_string problem))

let turn t settings ~thread ~operation ~heard ~control =
  let ( let*? ) promise run = Lwt.bind promise (function Ok value -> run value | Error _ as error -> Lwt.return error) in
  let input ?(images = []) text = `List (obj [ ("type", str "text"); ("text", str text) ] :: List.map (fun path -> obj [ ("type", str "localImage"); ("path", str path) ]) images) in
  let common theirs =
    [
      ("cwd", str settings.cwd);
      ("model", str settings.model);
      ("approvalPolicy", str "never");
      ("sandbox", str "read-only");
      ( "config",
        obj
          [
            ("web_search", str "disabled");
            ( "features",
              obj
                (List.map
                   (fun feature -> (feature, `Bool false))
                   [ "shell_tool"; "unified_exec"; "view_image"; "image_generation"; "apps"; "plugins"; "browser_use"; "computer_use"; "in_app_browser"; "tool_suggest"; "sleep_tool"; "goals"; "hooks" ]) );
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
                             ("default_tools_approval_mode", str "approve");
                           ] );
                     ])
                   settings.tools
                @ List.map (fun name -> (name, obj [ ("enabled", `Bool false) ])) theirs) );
          ] );
    ]
  in
  let theirs () =
    Lwt.map
      (function
        | Ok result -> (
            match field "mcp_servers" (field "config" result) with
            | `Assoc servers -> Ok (List.filter (fun name -> name <> "teaide") (List.map fst servers))
            | _ -> Ok [])
        | Error report -> Error ("Codex did not show its configuration, so its own MCP servers could not be kept off: " ^ report))
      (request t "config/read" (obj [ ("cwd", str settings.cwd) ]))
  in
  let identified result = Option.to_result ~none:"Codex did not identify its thread." (string "id" (field "thread" result)) in
  let*? thread_id =
    match thread with
    | Resumed id when Hashtbl.mem t.loaded id -> Lwt.return_ok id
    | Resumed id ->
        let*? theirs = theirs () in
        Lwt.map (Result.map (fun _ -> id)) (request t "thread/resume" (obj ((("threadId", str id) :: common theirs) @ [ ("excludeTurns", `Bool true) ])))
    | Fresh Kept ->
        let*? theirs = theirs () in
        Lwt.map (fun result -> Result.bind result identified) (request t "thread/start" (obj (common theirs)))
    | Fresh Ephemeral ->
        let*? theirs = theirs () in
        Lwt.map (fun result -> Result.bind result identified) (request t "thread/start" (obj (common theirs @ [ ("ephemeral", `Bool true) ])))
    | Forked { parent; through } ->
        let*? theirs = theirs () in
        Lwt.map
          (fun result ->
            Result.bind (Result.bind result identified) (fun id ->
                match String.equal id parent with true -> Error "Codex gave the fork its parent's thread." | false -> Ok id))
          (request t "thread/fork"
             (obj (([ ("threadId", str parent); ("lastTurnId", str through); ("ephemeral", `Bool false) ] @ common theirs) @ [ ("excludeTurns", `Bool true) ])))
  in
  Hashtbl.replace t.loaded thread_id ();
  let native_turn = ref None and answer = ref Streaming.Reply.empty and messages = Hashtbl.create 4 and spent = ref Llm.unused in
  let finished, finish = Lwt.task () in
  let emit event =
    answer := Streaming.Reply.heard !answer event;
    heard event
  in
  let settle outcome =
    match Lwt.state finished with
    | Sleep ->
        control None;
        t.listener <- (fun _ _ -> ());
        t.closing <- ignore;
        Lwt.wakeup_later finish outcome
    | Return _ | Fail _ -> ()
  in
  let in_turn params =
    match !native_turn with
    | Some turn -> string "threadId" params = Some thread_id && Option.value ~default:turn (string "turnId" params) = turn
    | None -> false
  in
  t.closing <- (fun reason -> settle (Error reason));
  t.listener <-
    (fun method_ params ->
      match method_ with
      | "turn/started" when string "threadId" params = Some thread_id && Option.is_none !native_turn -> native_turn := string "id" (field "turn" params)
      | "item/agentMessage/delta" when in_turn params -> (
          match (string "itemId" params, string "delta" params) with
          | Some id, Some delta ->
              let buffer = Option.value ~default:(Buffer.create 128) (Hashtbl.find_opt messages id) in
              Hashtbl.replace messages id buffer;
              Buffer.add_string buffer delta;
              emit (Message (Buffer.contents buffer))
          | _ -> ())
      | "item/completed" when in_turn params -> (
          let item = field "item" params in
          match string "type" item with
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
          let last = field "last" (field "tokenUsage" params) in
          let count key = Option.value ~default:0 (Yojson.Safe.Util.to_int_option (field key last)) in
          let cached = count "cachedInputTokens" in
          spent :=
            {
              Llm.input = !spent.input + max 0 (count "inputTokens" - cached);
              cached = !spent.cached + cached;
              output = !spent.output + count "outputTokens";
              written = !spent.written + count "cacheWriteInputTokens";
            };
          emit (Usage !spent)
      | "turn/completed" when in_turn params -> (
          let turn = field "turn" params in
          match (string "id" turn = !native_turn, string "status" turn) with
          | true, Some "completed" ->
              emit (Stopped "end_turn");
              settle (Ok { reply = !answer; thread = thread_id; turn = Option.value ~default:"" !native_turn })
          | true, (Some _ | None) -> settle (Error (Option.value ~default:"Codex did not complete its turn." (string "message" (field "error" turn))))
          | false, _ -> ())
      | _ -> ());
  Lwt.on_cancel finished (fun () ->
      control None;
      t.listener <- (fun _ _ -> ());
      t.closing <- ignore;
      Option.iter
        (fun turn -> Lwt.async (fun () -> Lwt.map ignore (request t "turn/interrupt" (obj [ ("threadId", str thread_id); ("turnId", str turn) ]))))
        !native_turn);
  let started =
    match operation with
    | Prompt { text; images } -> request t "turn/start" (obj [ ("threadId", str thread_id); ("input", input ~images text); ("effort", str settings.effort) ])
    | Review_working_tree -> request t "review/start" (obj [ ("threadId", str thread_id); ("delivery", str "inline"); ("target", obj [ ("type", str "uncommittedChanges") ]) ])
  in
  Lwt.async (fun () ->
      Lwt.map
        (function
          | Error report -> settle (Error report)
          | Ok started -> (
              match string "id" (field "turn" started) with
              | None -> settle (Error "Codex did not identify its turn.")
              | Some turn_id -> (
                  native_turn := Some turn_id;
                  match operation with
                  | Review_working_tree -> ()
                  | Prompt _ ->
                      control
                        (Some
                           (fun text ->
                             Lwt.map
                               (fun response ->
                                 Result.bind response (fun response ->
                                     match string "turnId" response with
                                     | Some accepted when accepted = turn_id -> Ok ()
                                     | _ -> Error "Codex did not confirm the correction for the active turn."))
                               (request t "turn/steer" (obj [ ("threadId", str thread_id); ("expectedTurnId", str turn_id); ("input", input text) ])))))))
        started);
  finished

let live t = match t.standing with Open -> `Live | Gone _ -> `Closed

let closed t =
  t.standing <- Gone "The Codex app server was stopped.";
  Wire.close t.wire
