let api ~module_name ~integration (tools : Client.tool list) =
  let open Yojson.Safe.Util in
  let text = function `String text -> Some text | _ -> None in
  let parameter required (key, schema) =
    let typed =
      match (Option.bind (path [ "type" ] schema) text, Option.bind (path [ "items"; "type" ] schema) text) with
      | Some (("string" | "integer" | "number" | "boolean") as kind), _ -> `Assoc [ ("type", `String kind) ]
      | Some "array", Some (("string" | "integer" | "number" | "boolean") as item) ->
          `Assoc [ ("type", `String "array"); ("items", `Assoc [ ("type", `String item) ]) ]
      | _ -> `Assoc [ ("type", `String "object") ]
    in
    `Assoc
      [
        ("name", `String key);
        ("in", `String "query");
        ("required", `Bool (List.mem key required));
        ("schema", typed);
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
                                  (List.map (parameter required)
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
