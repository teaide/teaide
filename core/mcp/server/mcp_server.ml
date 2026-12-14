open Lwt.Syntax

type person = {
  runs : Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t;
  tools : Integration.Surface.t;
  calls : client:string -> Integration.Surface.entry -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t;
  heard : after:int -> int * Yojson.Safe.t list;
  later : int -> unit Lwt.t;
  drawn : Yojson.Safe.t -> Yojson.Safe.t;
}

type resource = { uri : string; name : string; about : string; mime : string; text : string }

(** Whether a session follows the person's feed. *)
type subscription = Unsubscribed | Subscribed

(** Where a session's notifications go. *)
type sink = Silent | Sink of (Yojson.Safe.t -> unit Lwt.t)

type session = { mutable subscription : subscription; mutable sink : sink; mutable client : string }

let events = "teaide://events"
let session () = { subscription = Unsubscribed; sink = Silent; client = "An agent" }
let notifying session send = session.sink <- Sink send

let followed person session =
  let rec follow cursor =
    let* () = person.later cursor in
    let cursor, heard = person.heard ~after:cursor in
    let* () =
      match (heard, session.subscription, session.sink) with
      | _ :: _, Subscribed, Sink send ->
          send (`Assoc [ ("jsonrpc", `String "2.0"); ("method", `String "notifications/resources/updated"); ("params", `Assoc [ ("uri", `String events) ]) ])
      | [], _, _ | _, Unsubscribed, _ | _, _, Silent -> Lwt.return_unit
    in
    follow cursor
  in
  follow (fst (person.heard ~after:max_int))

let answer resources person session message =
  let field key = match message with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let param key = Yojson.Safe.Util.member key (match field "params" with `Assoc _ as params -> params | _ -> `Assoc []) in
  let respond result = Lwt.return_some (`Assoc [ ("jsonrpc", `String "2.0"); ("id", field "id"); ("result", result) ]) in
  let failed code text = Lwt.return_some (`Assoc [ ("jsonrpc", `String "2.0"); ("id", field "id"); ("error", `Assoc [ ("code", `Int code); ("message", `String text) ]) ]) in
  let tool_result outcome =
    let json = person.drawn (match outcome with Ok json | Error json -> json) in
    respond
      (`Assoc
        ([ ("content", `List [ `Assoc [ ("type", `String "text"); ("text", `String (Yojson.Safe.to_string json)) ] ]) ]
        @ (match json with `Assoc _ -> [ ("structuredContent", json) ] | _ -> [])
        @ [ ("isError", `Bool (Result.is_error outcome)) ]))
  in
  let feed () =
    let cursor, heard = person.heard ~after:0 in
    let last = List.filteri (fun at _ -> at >= List.length heard - Mcp_api.Listen.most) heard in
    Yojson.Safe.to_string (Mcp_api.Listen.answer ~cursor last)
  in
  let listing =
    List.map
      (fun resource -> `Assoc [ ("uri", `String resource.uri); ("name", `String resource.name); ("description", `String resource.about); ("mimeType", `String resource.mime) ])
      resources
    @ [
        `Assoc
          [
            ("uri", `String events);
            ("name", `String "Your feed");
            ("description", `String "The events your page gets, the last 200, and the cursor after them; subscribe to be told when it moves.");
            ("mimeType", `String "application/json");
          ];
      ]
  in
  let listened (listen : Mcp_api.Listen.t) =
    let deadline = Unix.gettimeofday () +. listen.wait in
    let rec poll after =
      let cursor, heard = person.heard ~after in
      match Mcp_api.Listen.kept listen heard with
      | _ :: _ as kept ->
          let taken = List.filteri (fun at _ -> at < Mcp_api.Listen.most) kept in
          let cursor =
            match List.length kept > Mcp_api.Listen.most with
            | true -> Option.value ~default:cursor (Option.bind (List.nth_opt taken (Mcp_api.Listen.most - 1)) (fun event -> Yojson.Safe.Util.(to_int_option (member "seq" event))))
            | false -> cursor
          in
          Lwt.return (Mcp_api.Listen.answer ~cursor taken)
      | [] -> (
          match deadline -. Unix.gettimeofday () with
          | remaining when remaining <= 0. -> Lwt.return (Mcp_api.Listen.answer ~cursor [])
          | remaining ->
              let* moved = Lwt.pick [ Lwt.map (fun () -> `Moved) (person.later cursor); Lwt.map (fun () -> `Waited) (Lwt_unix.sleep remaining) ] in
              match moved with `Moved -> poll cursor | `Waited -> Lwt.return (Mcp_api.Listen.answer ~cursor []))
    in
    poll listen.after
  in
  match (field "id", field "method") with
  | `Null, _ -> Lwt.return_none
  | _, `String "initialize" ->
      (match Yojson.Safe.Util.member "name" (param "clientInfo") with `String name when String.trim name <> "" -> session.client <- String.trim name | _ -> ());
      respond
        (`Assoc
          [
            ("protocolVersion", match param "protocolVersion" with `String version -> `String version | _ -> `String "2025-06-18");
            ( "capabilities",
              `Assoc
                [
                  ("tools", `Assoc [ ("listChanged", `Bool false) ]);
                  ("resources", `Assoc [ ("subscribe", `Bool true); ("listChanged", `Bool false) ]);
                  ("prompts", `Assoc [ ("listChanged", `Bool false) ]);
                ] );
            ("serverInfo", `Assoc [ ("name", `String "teaide"); ("version", `String "1") ]);
            ( "instructions",
              `String
                "TeaIDE: every call acts as the person you work for, with their rights. Read teaide://api/reference first; \
                 `listen` follows the room; the prompts are recipes (build_widget, listen_to_room, ask_person, share_agent)." );
          ])
  | _, `String "ping" -> respond (`Assoc [])
  | _, `String "tools/list" ->
      respond
        (`Assoc
          [
            ( "tools",
              `List
                (List.map Mcp_api.Tool.listed Mcp_api.Tool.all
                @ [ Mcp_api.Listen.listed ]
                @ List.map Integration.Surface.listed (Integration.Surface.entries person.tools)) );
          ])
  | _, `String "tools/call" -> (
      let arguments = match param "arguments" with `Null -> `Assoc [] | arguments -> arguments in
      match (param "name", arguments) with
      | `String name, `Assoc _ when name = Mcp_api.Listen.name ->
          Result.fold
            ~error:(fun refusal -> tool_result (Error (`Assoc [ ("refused", `String (Mcp_api.Listen.explained refusal)) ])))
            ~ok:(fun listen -> Lwt.bind (listened listen) (fun answered -> tool_result (Ok answered)))
            (Mcp_api.Listen.of_arguments arguments)
      | `String name, `Assoc _ -> (
          match (Mcp_api.Tool.named name, Integration.Surface.called person.tools (field "params")) with
          | Some tool, _ -> (
              let json = Mcp_api.Tool.command tool arguments in
              match (Mcp_api.Call.command tool.call json, Protocol.command_parsed json) with
              | Some command, _ ->
                  let* ran = person.runs command in
                  tool_result
                    (Result.map
                       (fun replies ->
                         `Assoc
                           [
                             ( "replies",
                               `List
                                 (List.map
                                    (fun reply -> match Protocol.inbound_to_json (Replied reply) with `Assoc [ ("reply", json) ] -> json | json -> json)
                                    replies) );
                           ])
                       (Result.map_error (fun problem -> `Assoc [ ("problem", (Protocol.problem_to_json problem :> Yojson.Safe.t)) ]) ran))
              | None, Error (`Protocol fault) ->
                  tool_result (Error (`Assoc [ ("refused", `String ("the arguments are no " ^ tool.call.kind)); ("fault", (Protocol.fault_to_json fault :> Yojson.Safe.t)) ]))
              | None, Ok _ -> tool_result (Error (`Assoc [ ("refused", `String ("the arguments are no " ^ tool.call.kind)) ])))
          | None, Ok (entry, arguments) -> Lwt.bind (person.calls ~client:session.client entry arguments) tool_result
          | None, Error _ -> failed (-32602) ("TeaIDE has no tool " ^ name ^ "."))
      | `String name, _ -> failed (-32602) ("The arguments of " ^ name ^ " are not an object.")
      | _, _ -> failed (-32602) "The call names no tool.")
  | _, `String "resources/list" -> respond (`Assoc [ ("resources", `List listing) ])
  | _, `String "resources/templates/list" -> respond (`Assoc [ ("resourceTemplates", `List []) ])
  | _, `String "resources/read" -> (
      match param "uri" with
      | `String uri when uri = events ->
          respond (`Assoc [ ("contents", `List [ `Assoc [ ("uri", `String uri); ("mimeType", `String "application/json"); ("text", `String (feed ())) ] ]) ])
      | `String uri ->
          Option.fold
            ~none:(failed (-32002) ("No resource " ^ uri ^ "."))
            ~some:(fun resource ->
              respond (`Assoc [ ("contents", `List [ `Assoc [ ("uri", `String uri); ("mimeType", `String resource.mime); ("text", `String resource.text) ] ]) ]))
            (List.find_opt (fun resource -> resource.uri = uri) resources)
      | _ -> failed (-32602) "The read names no uri.")
  | _, `String "resources/subscribe" -> (
      match param "uri" with
      | `String uri when uri = events ->
          session.subscription <- Subscribed;
          respond (`Assoc [])
      | _ -> failed (-32602) ("Only " ^ events ^ " can be subscribed to."))
  | _, `String "resources/unsubscribe" ->
      session.subscription <- Unsubscribed;
      respond (`Assoc [])
  | _, `String "prompts/list" -> respond (`Assoc [ ("prompts", `List (List.map Mcp_api.Prompt.listed Mcp_api.Prompt.all)) ])
  | _, `String "prompts/get" -> (
      match param "name" with
      | `String name ->
          Option.fold
            ~none:(failed (-32602) ("No prompt " ^ name ^ "."))
            ~some:(fun prompt ->
              respond
                (Mcp_api.Prompt.got prompt
                   (match param "arguments" with
                   | `Assoc given -> List.filter_map (fun (key, value) -> match value with `String text -> Some (key, text) | _ -> None) given
                   | _ -> [])))
            (Mcp_api.Prompt.named name)
      | _ -> failed (-32602) "The request names no prompt.")
  | _, `String other -> failed (-32601) ("Method not found: " ^ other)
  | _, _ -> failed (-32600) "The request names no method."
