type t = { name : string; call : Call.t; about : string; input : Yojson.Safe.t }

let rec shape : Schema.ty -> Yojson.Safe.t = function
  | String -> `Assoc [ ("type", `String "string") ]
  | Int -> `Assoc [ ("type", `String "integer") ]
  | Float -> `Assoc [ ("type", `String "number") ]
  | Id kind -> `Assoc [ ("type", `String "string"); ("description", `String ("The id of a " ^ kind ^ ".")) ]
  | Json -> `Assoc [ ("description", `String "Any JSON.") ]
  | Option inner -> `Assoc [ ("anyOf", `List [ shape inner; `Assoc [ ("type", `String "null") ] ]) ]
  | List inner -> `Assoc [ ("type", `String "array"); ("items", shape inner) ]
  | Record name ->
      Option.fold ~none:(`Assoc [ ("type", `String "object") ])
        ~some:(fun (record : Schema.record) -> fields record.fields [])
        (List.find_opt (fun (record : Schema.record) -> record.name = name) Schema.protocol.records)
  | Variant name ->
      Option.fold ~none:(`Assoc [ ("type", `String "object") ])
        ~some:(fun (variant : Schema.variant) ->
          `Assoc
            [
              ( "oneOf",
                `List
                  (List.map
                     (fun (case : Schema.case) ->
                       let tag = ("tag", `Assoc [ ("const", `String case.tag) ]) in
                       match case.carries with
                       | Bare -> fields [] [ tag ]
                       | Value carried -> fields [ { Schema.name = "value"; ty = carried } ] [ tag ]
                       | Fields (first, rest) -> fields (first :: rest) [ tag ])
                     variant.cases) );
            ])
        (List.find_opt (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants)

and fields (declared : Schema.field list) tagged =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc (tagged @ List.map (fun (field : Schema.field) -> (field.name, shape field.ty)) declared));
      ( "required",
        `List
          (List.map (fun (key, _) -> `String key) tagged
          @ List.filter_map (fun (field : Schema.field) -> match field.ty with Option _ -> None | _ -> Some (`String field.name)) declared) );
      ("additionalProperties", `Bool false);
    ]

let all =
  List.filter_map
    (fun (call : Call.t) ->
      Option.map
        (fun (command : Schema.command) ->
          { name = call.tool; call; about = command.about; input = fields command.fields [] })
        (List.find_opt (fun (command : Schema.command) -> command.kind = call.kind) Schema.protocol.commands))
    Call.all

let named name = List.find_opt (fun tool -> tool.name = name) all

let listed tool =
  `Assoc
    [
      ("name", `String tool.name);
      ("description", `String tool.about);
      ("inputSchema", tool.input);
      ("annotations", `Assoc [ ("readOnlyHint", `Bool (match tool.call.reach with Reads -> true | Shows | Changes -> false)) ]);
    ]

let command tool arguments = `Assoc [ ("kind", `String tool.call.kind); ("payload", arguments) ]
