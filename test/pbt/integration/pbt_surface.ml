open QCheck2

(** An integration the core hosts for a property: its name and its tools, each with its arguments' keys. *)
type hosted = { name : string; tools : (string * Integration.Client.access * string list) list }

let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Filename.temp_dir "teaide-pbt-surface-config-" "")

let stub =
  let file = Filename.temp_file "teaide-pbt-surface-web" ".json" in
  Yojson.Safe.to_file file
    (`Assoc
      [
        ("searches", `List [ `Assoc [ ("query", `String "eggs"); ("results", `List [ `Assoc [ ("title", `String "Eggs"); ("url", `String "https://example.com/eggs"); ("snippet", `String "") ] ]) ] ]);
        ("pages", `List [ `Assoc [ ("url", `String "https://example.com/eggs"); ("html", `String "<p>Six minutes.</p>") ] ]);
      ]);
  file

let hub integrations =
  let project = Filename.temp_dir "teaide-pbt-surface-" "" in
  let hub = Integration.Hub.start ~project ~path:[] in
  Result.iter_error (fun _ -> failwith "the web did not host") (Web.host hub (Web.Stubbed (Some ("file://" ^ stub))));
  List.iter
    (fun { name; tools } ->
      ignore
        (Integration.Hub.host hub ~name ~title:name ~category:"Test"
           ~changed:(fun () -> fst (Lwt.wait ()))
           (List.map
              (fun (tool, access, keys) ->
                Integration.Hub.served
                  {
                    Integration.Client.name = tool;
                    about = "The tool " ^ tool ^ ".";
                    access;
                    schema = `Assoc [ ("type", `String "object"); ("properties", `Assoc (List.map (fun key -> (key, `Assoc [ ("type", `String "string") ])) keys)) ];
                    answer = None;
                  }
                  ~touches:(Fun.const Integration.Touch.Nothing)
                  (fun arguments -> Lwt.return_ok (`Assoc [ ("echo", arguments) ])))
              tools)))
    integrations;
  hub

let hosted =
  let open Gen in
  let word = string_size ~gen:(char_range 'a' 'f') (int_range 1 6) in
  let tool = map3 (fun first separator rest -> first ^ separator ^ rest) word (oneof_list [ ""; "_"; "-" ]) word in
  let integration name =
    map
      (fun tools ->
        let safe = String.map (function '-' -> '_' | c -> c) in
        { name; tools = List.fold_left (fun kept ((tool, _, _) as row) -> match List.exists (fun (known, _, _) -> safe known = safe tool) kept with true -> kept | false -> kept @ [ row ]) [] tools })
      (list_size (int_range 1 4) (triple tool (oneof_list [ Integration.Client.Reads; Changes ]) (list_size (int_range 0 3) (oneof_list [ "query"; "path"; "id"; "text" ]))))
  in
  bind (int_range 0 3) (fun count -> flatten_list (List.filteri (fun at _ -> at < count) [ integration "acme"; integration "jira_demo"; integration "files-x" ]))

let print integrations = String.concat "; " (List.map (fun { name; tools } -> name ^ ": " ^ String.concat ", " (List.map (fun (tool, _, _) -> tool) tools)) integrations)
let safe name = name <> "" && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' -> true | _ -> false) name

let one_definition =
  Test.make ~name:"every transport offers the same tools: MCP lists exactly the calls teagent's modules make, with their schemas"
    ~count:(Pbt.count 60) ~print hosted (fun integrations ->
      let hub = hub integrations in
      let entries = Integration.Surface.entries (Integration.Hub.surface hub ~skipped:[]) in
      let modules = List.sort compare (List.concat_map (function Device.Hosted hosted when hosted.name <> "Integration" -> List.map fst hosted.calls | _ -> []) (Integration.Hub.devices hub)) in
      let listed = List.map Integration.Surface.listed entries in
      let names = List.map (fun (entry : Integration.Surface.entry) -> entry.mcp) entries in
      List.sort compare (List.map (fun (entry : Integration.Surface.entry) -> entry.call) entries) = modules
      && List.length (List.sort_uniq compare names) = List.length names
      && List.for_all safe names
      && List.for_all2
           (fun (entry : Integration.Surface.entry) (listed : Mcp_wire.Tool.t) ->
             listed.name = entry.mcp
             && listed.description = Some entry.tool.about
             && Option.fold ~none:false ~some:(fun schema -> Yojson.Safe.equal (Derived.Foreign.given schema) entry.tool.schema) listed.input_schema
             && Option.bind listed.annotations (fun annotations -> annotations.read_only_hint) = Some (entry.tool.access = Reads))
           entries listed
      && List.for_all (fun call -> List.mem call modules) [ "capabilities.request"; "web.search"; "web.fetch" ]
      || Test.fail_reportf "surface %s\nmodules %s" (String.concat " " (List.map (fun (entry : Integration.Surface.entry) -> entry.call) entries)) (String.concat " " modules))

let arguments = Gen.(map (fun fields -> `Assoc fields) (list_size (int_range 0 3) (pair (oneof_list [ "query"; "url"; "capability"; "why"; "work"; "x" ]) (map (fun text -> `String text) Pbt.utf8))))

let call_message name arguments = Json_rpc.request ~id:7 ~params:(`Assoc [ ("name", `String name); ("arguments", Yojson.Safe.to_basic arguments) ]) "tools/call"

let same_call =
  Test.make ~name:"an MCP tools/call reaches the very call a teagent program makes: the same integration, tool and arguments"
    ~count:(Pbt.count 60) ~print:(fun (integrations, _, _) -> print integrations)
    Gen.(triple hosted nat arguments)
    (fun (integrations, pick, arguments) ->
      let hub = hub integrations in
      let surface = Integration.Hub.surface hub ~skipped:[] in
      let entries = Integration.Surface.entries surface in
      let entry = List.nth entries (pick mod List.length entries) in
      let reached = ref None in
      let answered =
        Lwt_main.run
          (Integration.Mcp_host.answer surface
             (fun entry arguments ->
               reached := Some (entry.call, arguments);
               Lwt.return_ok Value.V_unit)
             (call_message entry.mcp arguments))
      in
      match (!reached, Integration.Hub.bound hub ~name:entry.call (Value.V_json arguments), answered) with
      | Some (call, given), Some bound, Some reply ->
          call = entry.call && Yojson.Safe.equal given arguments
          && Yojson.Safe.equal bound.arguments arguments
          && Integration.Surface.call_name ~module_name:(Integration.Hub.module_name bound.integration) bound.tool = entry.call
          && Capability.read ~integration:bound.integration ~tool:bound.tool given = Capability.read ~integration:bound.integration ~tool:bound.tool bound.arguments
          && (match reply with Json_rpc.Answer { id = Foreign (`Int 7); _ } -> true | _ -> false)
      | _ -> Test.fail_reportf "%s was not reached as %s" entry.mcp entry.call)

let unknown_refused =
  Test.make ~name:"an MCP call of a tool the surface does not list reaches nothing and is an error" ~count:(Pbt.count 100) Gen.(pair Pbt.utf8 arguments)
    (fun (name, arguments) ->
      let hub = hub [] in
      let surface = Integration.Hub.surface hub ~skipped:[] in
      let known = List.exists (fun (entry : Integration.Surface.entry) -> entry.mcp = name) (Integration.Surface.entries surface) in
      let reached = ref false in
      match Lwt_main.run (Integration.Mcp_host.answer surface (fun _ _ -> reached := true; Lwt.return_ok Value.V_unit) (call_message name arguments)) with
      | Some reply -> known || ((match reply with Json_rpc.Refusal _ -> true | _ -> false) && not !reached)
      | None -> false)

(** What a turn may reach of the web when one of its calls arrives. *)
type standing = Nothing_asked | Allowed_once | Not_now | Remembered

let gated =
  Test.make ~name:"a capability call is gated the same way whether a teagent program or an MCP client makes it"
    ~count:(Pbt.count 100)
    Gen.(triple (oneof_list [ Nothing_asked; Allowed_once; Not_now; Remembered ]) (oneof_list [ "web__search"; "web__fetch"; "capabilities__request" ]) (oneof_list [ "eggs"; "https://example.com/eggs"; "web"; "ftp://x"; "missing" ]))
    (fun (standing, name, value) ->
      let hub = hub [] in
      let surface = Integration.Hub.surface hub ~skipped:[] in
      let standing =
        match standing with
        | Nothing_asked -> Capability.standing ~remembered:[]
        | Allowed_once -> Capability.answered (Capability.standing ~remembered:[]) Capability.Web Capability.Once
        | Not_now -> Capability.answered (Capability.standing ~remembered:[]) Capability.Web Capability.Refused
        | Remembered -> Capability.standing ~remembered:[ Capability.Web ]
      in
      let arguments = `Assoc (match name with "web__search" -> [ ("query", `String value) ] | "web__fetch" -> [ ("url", `String value) ] | _ -> [ ("capability", `String value); ("why", `String "a test") ]) in
      let perform ~name argument =
        Option.fold ~none:(Lwt.return_error (Value.V_string "no such call"))
          ~some:(fun (bound : Integration.Hub.bound) ->
            match Capability.read ~integration:bound.integration ~tool:bound.tool bound.arguments with
            | Error Not_a_capability_call -> bound.run ()
            | Error _ -> Lwt.return_error (Value.V_string "unreadable")
            | Ok (Request _) -> Lwt.return_ok (Value.V_string "asked")
            | Ok (Use tool) -> (
                match Capability.reach standing tool with Ok _ -> bound.run () | Error (Not_requested _ | Put_off _ | Not_any_page) -> Lwt.return_error (Value.V_string "refused")))
          (Integration.Hub.bound hub ~name argument)
      in
      let entry = List.find (fun (entry : Integration.Surface.entry) -> entry.mcp = name) (Integration.Surface.entries surface) in
      let teagent = Lwt_main.run (perform ~name:entry.call (Value.V_json arguments)) in
      let mcp = Lwt_main.run (Integration.Mcp_host.answer surface (fun entry arguments -> perform ~name:entry.call (Value.V_json arguments)) (call_message name arguments)) in
      match mcp with
      | Some (Json_rpc.Answer { result; _ }) ->
          let called = Result.get_ok (Derived.Foreign.read Mcp_wire.Called.of_json result) in
          (match (called.outcome, teagent) with Failed, Error _ | Done, Ok _ -> true | _ -> false)
          && List.hd called.content
             = Text (match Result.fold ~ok:(fun value -> snd (Value.plain value)) ~error:(fun value -> snd (Value.plain value)) teagent with V_string text -> text | V_json json -> Yojson.Safe.to_string json | other -> Value.to_elm other)
      | Some _ | None -> false)

let () = Pbt.run [ one_definition; same_call; unknown_refused; gated ]
