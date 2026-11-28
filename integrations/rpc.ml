(** Why a JSON-RPC message gets no answer from a tool. *)
type fault =
  | Not_json of string  (** The line does not parse; the parser's report. *)
  | No_method  (** A request without a method. *)
  | Unknown_method of string
  | No_tool  (** A tool call that names no tool. *)
  | Unknown_tool of string

(** How a server runs tool calls: one after another, or each on its own thread so a slow call holds up no other. *)
type calls = Sequential | Concurrent

let serve ~name ~calls ~answers tools =
  Traced.start ~server:name;
  (match List.find_opt (fun (tool, _) -> not (List.exists (fun (known : Tool.t) -> known.name = tool) tools)) answers with
  | Some (tool, _) ->
      prerr_endline ("teaide-mcp " ^ name ^ ": an answer schema names no tool: " ^ tool);
      exit 2
  | None -> ());
  let output = Mutex.create () in
  let respond id result =
    Mutex.protect output (fun () ->
        print_endline (Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("id", id); result ]));
        flush stdout)
  in
  let failed id fault =
    let number, message, code, about =
      match fault with
      | Not_json report -> (-32700, "Parse error", "not_json", `String report)
      | No_method -> (-32600, "Invalid Request", "no_method", `Null)
      | Unknown_method meth -> (-32601, "Method not found", "unknown_method", `String meth)
      | No_tool -> (-32602, "Invalid params", "no_tool", `Null)
      | Unknown_tool tool -> (-32602, "Invalid params", "unknown_tool", `String tool)
    in
    respond id
      ( "error",
        `Assoc [ ("code", `Int number); ("message", `String message); ("data", `Assoc [ ("code", `String code); ("id", about) ]) ] )
  in
  let content text = `List [ `Assoc [ ("type", `String "text"); ("text", `String text) ] ] in
  let listed (tool : Tool.t) =
    `Assoc
      (Option.fold ~none:[] ~some:(fun answer -> [ ("outputSchema", Answer.json answer) ]) (List.assoc_opt tool.name answers)
      @ [
        ("name", `String tool.name);
        ("description", `String tool.about);
        ("annotations", `Assoc [ ("readOnlyHint", `Bool (tool.access = Reads)) ]);
        ( "inputSchema",
          `Assoc
            [
              ("type", `String "object");
              ( "properties",
                `Assoc
                  (List.map
                     (fun (field : Tool.field) ->
                       ( field.key,
                         `Assoc
                           ((match field.kind with
                            | `String -> [ ("type", `String "string") ]
                            | `Integer -> [ ("type", `String "integer") ]
                            | `Boolean -> [ ("type", `String "boolean") ]
                            | `Strings -> [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "string") ]) ]
                            | `Object -> [ ("type", `String "object") ]
                            | `Objects -> [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "object") ]) ]
                            | `Choice names -> [ ("type", `String "string"); ("enum", `List (List.map (fun name -> `String name) names)) ])
                           @ [ ("description", `String field.about) ]) ))
                     tool.fields) );
              ( "required",
                `List
                  (List.filter_map
                     (fun (field : Tool.field) -> if field.need = `Required then Some (`String field.key) else None)
                     tool.fields) );
            ] );
      ])
  in
  let called id params =
    let open Yojson.Safe.Util in
    let arguments = match member "arguments" params with `Null -> `Assoc [] | given -> given in
    match to_string_option (member "name" params) with
    | None -> failed id No_tool
    | Some wanted -> (
        match List.find_opt (fun (tool : Tool.t) -> tool.name = wanted) tools with
        | None -> failed id (Unknown_tool wanted)
        | Some tool ->
            respond id
              ( "result",
                match Traced.call ~server:name ~tool:tool.name params (fun () -> tool.run arguments) with
                | Ok structured ->
                    `Assoc
                      [ ("content", content (Yojson.Safe.to_string structured)); ("structuredContent", structured); ("isError", `Bool false) ]
                | Error failure ->
                    `Assoc
                      [
                        ("content", content failure.text);
                        ("structuredContent", `Assoc [ ("error", Tool.coded failure) ]);
                        ("isError", `Bool true);
                      ] ))
  in
  let rec loop () =
    match In_channel.input_line stdin with
    | None -> ()
    | Some line ->
        (match Yojson.Safe.from_string line with
        | exception Yojson.Json_error report -> failed `Null (Not_json report)
        | message -> (
            let open Yojson.Safe.Util in
            let id = member "id" message and params = member "params" message in
            match (to_string_option (member "method" message), id) with
            | _, `Null -> ()
            | Some "initialize", _ ->
                respond id
                  ( "result",
                    `Assoc
                      [
                        ("protocolVersion", `String "2025-06-18");
                        ("capabilities", `Assoc [ ("tools", `Assoc []) ]);
                        ("serverInfo", `Assoc [ ("name", `String ("teaide-" ^ name)); ("version", `String "0.1") ]);
                      ] )
            | Some "ping", _ -> respond id ("result", `Assoc [])
            | Some "tools/list", _ -> respond id ("result", `Assoc [ ("tools", `List (List.map listed tools)) ])
            | Some "tools/call", _ -> (
                match calls with Sequential -> called id params | Concurrent -> ignore (Thread.create (called id) params))
            | Some other, _ -> failed id (Unknown_method other)
            | None, _ -> failed id No_method));
        loop ()
  in
  loop ()
