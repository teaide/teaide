let api ~module_name ~integration (tools : Client.tool list) =
  let open Yojson.Safe.Util in
  let text = function `String text -> Some text | _ -> None in
  let parameter ~definitions required (key, schema) =
    let composed = function
      | `Assoc fields when List.exists (fun word -> List.mem_assoc word fields) [ "anyOf"; "oneOf"; "$ref" ] -> 
          let own = match List.assoc_opt "$defs" fields with Some (`Assoc own) -> own | _ -> [] in
          Some (`Assoc (("$defs", `Assoc (own @ List.filter (fun (name, _) -> not (List.mem_assoc name own)) definitions)) :: List.remove_assoc "$defs" fields))
      | _ -> None
    in
    let rec typed schema =
      match (path [ "type" ] schema, Option.bind (path [ "items"; "type" ] schema) text) with
      | Some (`String (("string" | "integer" | "number" | "boolean") as kind)), _ -> `Assoc [ ("type", `String kind) ]
      | Some (`String "array"), Some (("string" | "integer" | "number" | "boolean") as item) ->
          `Assoc [ ("type", `String "array"); ("items", `Assoc [ ("type", `String item) ]) ]
      | Some (`String "array"), None ->
          Option.fold
            ~none:(`Assoc [ ("type", `String "object") ])
            ~some:(fun item -> `Assoc [ ("type", `String "array"); ("items", item) ])
            (Option.bind (path [ "items" ] schema) composed)
      | Some (`List _), _ -> (
          match Schema.bare schema with
          | `Assoc fields as bare when bare <> schema && List.mem_assoc "type" fields -> `Assoc [ ("anyOf", `List [ typed bare; `Assoc [ ("type", `String "null") ] ]) ]
          | _ -> `Assoc [ ("type", `String "object") ])
      | _ -> Option.value ~default:(`Assoc [ ("type", `String "object") ]) (composed schema)
    in
    `Assoc
      [
        ("name", `String key);
        ("in", `String "query");
        ("required", `Bool (List.mem key required));
        ("schema", typed schema);
      ]
  in
  Api.parsed ~name:module_name
    ~base:(Some ("https://" ^ integration ^ ".teaide.invalid"))
    ~token:None ~only:[]
    (`Assoc
       [
         ("openapi", `String "3.0.0");
         ( "paths",
           `Assoc
             (List.map
                (fun (tool : Client.tool) ->
                  let required =
                    match path [ "required" ] tool.schema with Some (`List names) -> List.filter_map text names | _ -> []
                  in
                  ( "/" ^ tool.name,
                    `Assoc
                      [
                        ( (match tool.access with Reads -> "get" | Changes -> "post"),
                          `Assoc
                            [
                              ("operationId", `String tool.name);
                              ("summary", `String tool.about);
                              ( "parameters",
                                `List
                                  (List.map (parameter ~definitions:(match path [ "$defs" ] tool.schema with Some (`Assoc definitions) -> definitions | _ -> []) required)
                                     (match path [ "properties" ] tool.schema with Some (`Assoc properties) -> properties | _ -> [])) );
                            ] );
                      ] ))
                tools) );
       ])

let arguments api (operation : Api.operation) argument =
  let rec plain = function Value.V_labelled { value; _ } -> plain value | value -> value in
  let given = function
    | Value.V_constr { constructor = { name = "Just"; _ }; arguments = [ value ] } -> Some (plain value)
    | Value.V_constr { constructor = { name = "Nothing"; _ }; arguments = [] } -> None
    | value -> Some value
  in
  let rec encoded (shape : Api.shape) value : Yojson.Safe.t =
    match (shape, plain value) with
    | Alias alias, value -> encoded (Api.alias api alias) value
    | Raw, V_string text -> ( match Yojson.Safe.from_string text with json -> json | exception Yojson.Json_error _ -> `String text)
    | Text, V_string text -> `String text
    | Whole, V_number number -> `Int (Float.to_int number)
    | Fraction, V_number number -> `Float number
    | Truth, V_bool truth -> `Bool truth
    | Listed inner, V_list values -> `List (List.map (encoded inner) values)
    | Record fields, V_record values -> `Assoc (named fields values)
    | Union { variants = first, rest; _ }, V_constr { constructor = { name; _ }; arguments } ->
        Option.fold ~none:`Null
          ~some:(fun (variant : Api.variant) ->
            match (variant.carries, arguments) with
            | Bare, [] -> `String variant.tag
            | Tuple shapes, _ when List.compare_lengths shapes arguments = 0 -> `List (`String variant.tag :: List.map2 encoded shapes arguments)
            | (Bare | Tuple _), _ -> `Null)
          (List.find_opt (fun (variant : Api.variant) -> String.equal variant.constructor name) (first :: rest))
    | _, _ -> `Null
  and named fields values =
    List.filter_map
      (fun (field : Api.field) ->
        Option.map
          (fun value -> ((match field.json with "" -> "body" | key -> key), encoded field.shape value))
          (Option.bind (List.assoc_opt field.elm values) (fun value -> given (plain value))))
      fields
  in
  `Assoc
    (named
       (List.map (fun (parameter : Api.parameter) -> parameter.field) operation.parameters @ Option.to_list operation.body)
       (match plain argument with
       | V_record parts -> List.concat_map (fun (_, part) -> match plain part with Value.V_record values -> values | _ -> []) parts
       | _ -> []))
