open QCheck2

let rec fits schema json =
  let field key = match schema with `Assoc fields -> List.assoc_opt key fields | _ -> None in
  let any key = Option.fold ~none:false ~some:(function `List schemas -> List.exists (fun schema -> fits schema json) schemas | _ -> false) (field key) in
  let one key = Option.fold ~none:false ~some:(function `List schemas -> List.length (List.filter (fun schema -> fits schema json) schemas) = 1 | _ -> false) (field key) in
  match (field "anyOf", field "oneOf", field "const", field "type", json) with
  | Some _, _, _, _, _ -> any "anyOf"
  | None, Some _, _, _, _ -> one "oneOf"
  | None, None, Some expected, _, _ -> expected = json
  | None, None, None, Some (`List types), _ ->
      List.exists (fun given -> fits (match schema with `Assoc fields -> `Assoc (("type", given) :: List.remove_assoc "type" fields) | _ -> schema) json) types
  | None, None, None, Some (`String "null"), `Null -> true
  | None, None, None, Some (`String "string"), `String _ -> Option.fold ~none:true ~some:(function `List allowed -> List.mem json allowed | _ -> false) (field "enum")
  | None, None, None, Some (`String "integer"), `Int _ -> true
  | None, None, None, Some (`String "number"), (`Int _ | `Float _) -> true
  | None, None, None, Some (`String "boolean"), `Bool _ -> true
  | None, None, None, Some (`String "array"), `List items -> (
      match field "prefixItems" with
      | Some (`List schemas) -> List.compare_lengths schemas items = 0 && List.for_all2 fits schemas items
      | Some _ | None -> Option.fold ~none:true ~some:(fun item -> List.for_all (fits item) items) (field "items"))
  | None, None, None, Some (`String "object"), `Assoc members ->
      let properties = match field "properties" with Some (`Assoc properties) -> properties | _ -> [] in
      let required = match field "required" with Some (`List required) -> List.filter_map (function `String key -> Some key | _ -> None) required | _ -> [] in
      let closed = field "additionalProperties" = Some (`Bool false) in
      List.for_all (fun key -> List.mem_assoc key members) required
      && List.for_all
           (fun (key, value) -> Option.fold (List.assoc_opt key properties) ~none:(not closed) ~some:(fun schema -> fits schema value))
           members
  | None, None, None, None, _ -> true
  | None, None, None, Some _, _ -> false

let tool = Gen.oneof_list Mcp_api.Tool.all

let argued =
  Gen.bind tool (fun (tool : Mcp_api.Tool.t) ->
      Gen.map (fun (_, payload) -> (tool, payload)) (Arbitrary.message (List.map Schema.message_of_command (List.filter (fun (command : Schema.command) -> command.kind = tool.call.kind) Schema.protocol.commands))))

let print_argued ((tool : Mcp_api.Tool.t), payload) = tool.name ^ " " ^ Yojson.Safe.to_string payload

let member role = Team.Member.seated { handle = Team.Handle.of_name "Asya"; name = "Asya"; email = "asya@example.invalid"; team = ""; title = ""; layer = None; github = None } role

type person = { role : Team.Role.t; held : string option; reader : Team.Veil.reader }

let person =
  Gen.(
    map3
      (fun role held reader -> { role; held; reader = (match (held, reader) with Some _, _ -> Team.Veil.Guest | None, reader -> reader) })
      (oneof_list Team.Role.all)
      (option (oneof_list [ "thread:t1"; "thread:t2"; "goal:g1" ]))
      (oneof_list Team.Veil.[ Owner; Guest ]))

let print_person { role; held; reader } =
  Team.Role.to_string role ^ " held=" ^ Option.value ~default:"-" held ^ " reader=" ^ match reader with Owner -> "owner" | Guest -> "guest"

let admitted { role; held; reader } command =
  Team.Admission.command (member role) (Option.map (fun key -> Team.Sight.hold (Result.get_ok (Team.Room.of_key key))) held) reader ~owners:(fun _ -> None) command

let message =
  let id = Gen.(map (fun json -> Derived.Foreign.Foreign json) (oneof [ map (fun n -> `Int n) nat; map (fun text -> `String text) Pbt.utf8 ])) in
  let params = Gen.(option (map (fun fields -> Derived.Foreign.Foreign (`Assoc (List.map (fun (key, value) -> (key, `String value)) fields))) (list_size (int_range 0 3) (pair Pbt.utf8 Pbt.utf8)))) in
  let words = Gen.oneof_list [ "initialize"; "tools/call"; "ping"; "notifications/initialized" ] in
  Gen.oneof
    [
      Gen.map3 (fun id method_ params -> Json_rpc.Request { id; method_; params }) id words params;
      Gen.map2 (fun method_ params -> Json_rpc.Notification { method_; params }) words params;
      Gen.map2 (fun id result -> Json_rpc.Answer { id; result = Option.value ~default:(Derived.Foreign.Foreign `Null) result }) id params;
      Gen.map3 (fun id code message -> Json_rpc.Refusal { id; fault = { code; message } }) (Gen.oneof [ id; Gen.pure (Derived.Foreign.Foreign `Null) ]) Gen.(option int) Gen.(option Pbt.utf8);
    ]

let written message =
  let fields = function None -> [] | Some (Derived.Foreign.Foreign json) -> [ json ] in
  let basic : Yojson.Basic.t -> Yojson.Basic.t = Fun.id in
  basic
    (`Assoc
      (("jsonrpc", `String "2.0")
      ::
      (match message with
      | Json_rpc.Request { id = Foreign id; method_; params } -> (("id", id) :: ("method", `String method_) :: List.map (fun params -> ("params", params)) (fields params))
      | Notification { method_; params } -> ("method", `String method_) :: List.map (fun params -> ("params", params)) (fields params)
      | Answer { id = Foreign id; result = Foreign result } -> [ ("id", id); ("result", result) ]
      | Refusal { id = Foreign id; fault } ->
          [ ("id", id); ("error", `Assoc (List.concat [ Option.fold ~none:[] ~some:(fun code -> [ ("code", `Int code) ]) fault.code; Option.fold ~none:[] ~some:(fun text -> [ ("message", `String text) ]) fault.message ])) ])))

let () =
  let count = Pbt.count 400 in
  Pbt.run
    [
      Test.make ~name:"a JSON-RPC message is written as MCP writes it and read back as the same message" ~count message (fun message ->
          let json = Json_rpc.to_json Versioned message in
          Yojson.Basic.to_string json = Yojson.Basic.to_string (written message)
          && Json_rpc.read (Foreign json) = Some message
          && Json_rpc.parsed (Yojson.Basic.to_string (Json_rpc.to_json Bare message)) = Some message
          || Test.fail_reportf "%s" (Yojson.Basic.to_string json));
      Test.make ~name:"every argument a generated tool's command takes fits the tool's input schema" ~count ~print:print_argued argued
        (fun ((tool : Mcp_api.Tool.t), payload) -> fits tool.input payload || Test.fail_reportf "%s does not fit %s" (Yojson.Safe.to_string payload) (Yojson.Safe.to_string tool.input));
      Test.make ~name:"a generated tool's arguments make a command of its kind, the same the widget's call makes" ~count ~print:print_argued argued
        (fun ((tool : Mcp_api.Tool.t), payload) ->
          let json = `Assoc [ ("kind", `String tool.call.kind); ("payload", payload) ] in
          match (Result.to_option (Mcp_api.Tool.command tool payload), Option.bind (Mcp_api.Call.of_call tool.call.call) (fun call -> Mcp_api.Call.command call json)) with
          | Some made, Some widget -> Protocol.command_to_json made = Protocol.command_to_json widget || Test.fail_report "the two routes made different commands"
          | None, _ | _, None -> Test.fail_report "no command");
      Test.make ~name:"no MCP call succeeds where the same widget call is refused, over persons, scopes and commands" ~count
        ~print:(Print.pair print_person print_argued) (Gen.pair person argued)
        (fun (person, ((tool : Mcp_api.Tool.t), payload)) ->
          let mcp =
            Option.bind (Mcp_api.Tool.named tool.name) (fun (named : Mcp_api.Tool.t) ->
                Option.map (admitted person) (Result.to_option (Mcp_api.Tool.command named payload)))
          in
          let widget =
            Option.bind (Mcp_api.Call.of_call tool.call.call) (fun call ->
                Option.map (admitted person) (Mcp_api.Call.command call (`Assoc [ ("kind", `String call.kind); ("payload", payload) ])))
          in
          match (mcp, widget) with
          | Some (Ok _), (None | Some (Error _)) -> Test.fail_report "MCP ran what the widget host refused"
          | Some (Ok (_, ran)), Some (Ok (_, widget)) -> Protocol.command_to_json ran = Protocol.command_to_json widget || Test.fail_report "the two ran different commands"
          | (None | Some (Error _)), _ -> true);
      Test.make ~name:"every call a generated tool makes is one a compiled widget library module hosts" ~count:(List.length Mcp_api.Call.all)
        ~print:(fun (call : Mcp_api.Call.t) -> call.call)
        (Gen.oneof_list Mcp_api.Call.all)
        (fun (call : Mcp_api.Call.t) ->
          List.exists (function Device.Hosted hosted -> List.mem_assoc call.call hosted.calls | _ -> false) Widgets.Host.hosted
          || Test.fail_reportf "no widget library module hosts %s" call.call);
      Test.make ~name:"a call's card says what it does in one plain line, never its arguments as JSON" ~count ~print:print_argued argued
        (fun ((tool : Mcp_api.Tool.t), payload) ->
          Option.fold ~none:true
            ~some:(fun command ->
              let said = Mcp_api.Said.command ~agent:(fun _ key -> key) command in
              let json = Yojson.Safe.to_string payload in
              let rec within at = at + String.length json <= String.length said && (String.sub said at (String.length json) = json || within (at + 1)) in
              (String.trim said <> "" && not (String.contains said '\n'))
              && (json = "{}" || not (within 0))
              || Test.fail_reportf "%S" said)
            (Result.to_option (Mcp_api.Tool.command tool payload)));
      Test.make ~name:"a guest held to one chat never reaches another chat's queue, plan or spend" ~count
        ~print:(fun (held, other, kind) -> held ^ " / " ^ other ^ " / " ^ kind)
        Gen.(triple (oneof_list [ "t1"; "t2" ]) (oneof_list [ "t1"; "t2"; "t3" ]) (oneof_list [ "queue.list"; "queue.raise"; "queue.send"; "queue.remove"; "plan.read"; "plan.write"; "plan.give"; "spend.read" ]))
        (fun (held, other, kind) ->
          let command : Protocol.command =
            match kind with
            | "queue.list" -> Queue_list { session = Thread_session { conversation = Conversation_id other } }
            | "queue.raise" -> Queue_raise { session = Thread_session { conversation = Conversation_id other }; number = 1 }
            | "queue.send" -> Queue_send { session = Thread_session { conversation = Conversation_id other }; number = 1 }
            | "queue.remove" -> Queue_remove { session = Thread_session { conversation = Conversation_id other }; number = 1 }
            | "plan.read" -> Plan_read { conversation = Conversation_id other }
            | "plan.write" -> Plan_write { conversation = Conversation_id other; title = "a task" }
            | "plan.give" -> Plan_give { conversation = Conversation_id other; task = 1; agent = "Codex"; lease = None }
            | _ -> Spend_read { conversation = Conversation_id other }
          in
          match (admitted { role = Team.Role.Approver; held = Some ("thread:" ^ held); reader = Guest } command, held = other) with
          | Ok _, true | Error _, false -> true
          | Ok _, false -> Test.fail_report "reached another chat"
          | Error problem, true -> Test.fail_reportf "refused in its own chat: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem)));
      Test.make ~name:"a guest held to one chat never says anything in another" ~count
        ~print:(fun (held, other, text) -> held ^ " / " ^ other ^ " / " ^ text)
        Gen.(triple (oneof_list [ "t1"; "t2" ]) (oneof_list [ "t1"; "t2"; "t3" ]) Pbt.utf8)
        (fun (held, other, text) ->
          let say = Option.get (Mcp_api.Tool.named "chat__say") in
          let payload = `Assoc [ ("text", `String text); ("session", `List [ `String "thread"; `Assoc [ ("conversation", `String other) ] ]) ] in
          match (Option.map (admitted { role = Team.Role.Builder; held = Some ("thread:" ^ held); reader = Guest }) (Result.to_option (Mcp_api.Tool.command say payload)), held = other) with
          | Some (Ok _), true | Some (Error _), false -> true
          | Some (Ok _), false -> Test.fail_report "said in another chat"
          | Some (Error problem), true -> Test.fail_reportf "refused in its own chat: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem))
          | None, _ -> Test.fail_report "no command");
    ]
