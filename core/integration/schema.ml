type t = Text | Whole | Fraction | Truth | Many of t | Fields of field list | Nullable of t | Any
and field = { key : string; need : need; shape : t }
and need = Required | Optional

let rec of_json (json : Yojson.Safe.t) =
  let nullable = function Nullable shape -> Nullable shape | Any -> Any | shape -> Nullable shape in
  let null (json : Yojson.Safe.t) = match json with `Assoc fields -> List.assoc_opt "type" fields = Some (`String "null") | _ -> false in
  match json with
  | `Assoc fields -> (
      let member key = List.assoc_opt key fields in
      let alternatives = match (member "anyOf", member "oneOf") with Some (`List options), _ | None, Some (`List options) -> Some options | _ -> None in
      let typed name =
        match name with
        | "string" -> Text
        | "integer" -> Whole
        | "number" -> Fraction
        | "boolean" -> Truth
        | "array" -> Many (Option.fold ~none:Any ~some:of_json (member "items"))
        | "object" -> (
            match member "properties" with
            | Some (`Assoc properties) ->
                let required = match member "required" with Some (`List keys) -> List.filter_map (function `String key -> Some key | _ -> None) keys | _ -> [] in
                let unique =
                  List.fold_left (fun kept (key, schema) -> if List.mem_assoc key kept then kept else kept @ [ (key, schema) ]) [] properties
                in
                (match unique with
                | [] -> Any
                | unique -> Fields (List.map (fun (key, schema) -> { key; need = (if List.mem key required then Required else Optional); shape = of_json schema }) unique))
            | Some _ | None -> Any)
        | _ -> Any
      in
      match (alternatives, member "type") with
      | Some options, _ -> (
          let word (json : Yojson.Safe.t) = match json with `Assoc fields -> (match List.assoc_opt "const" fields with Some (`String _) -> true | _ -> false) | _ -> false in
          let held = List.filter (fun option -> not (null option)) options in
          let shape = match (held, List.for_all word held) with _ :: _, true -> Text | [ only ], false -> of_json only | _, _ -> Any in
          match List.exists null options with true -> nullable shape | false -> shape)
      | None, Some (`String name) -> typed name
      | None, Some (`List names) -> (
          let names = List.filter_map (function `String name -> Some name | _ -> None) names in
          match (List.filter (fun name -> name <> "null") names, List.mem "null" names) with
          | [ only ], true -> nullable (typed only)
          | [ only ], false -> typed only
          | _ -> Any)
      | None, (Some _ | None) -> (
          match (member "properties", member "items") with Some _, _ -> typed "object" | None, Some _ -> typed "array" | None, None -> Any))
  | _ -> Any

let bare (property : Yojson.Safe.t) : Yojson.Safe.t =
  let null = function `Assoc fields -> List.assoc_opt "type" fields = Some (`String "null") | _ -> false in
  match property with
  | `Assoc fields -> (
      let beside = List.filter (fun (key, _) -> not (List.mem key [ "type"; "anyOf"; "oneOf" ])) fields in
      match (List.assoc_opt "type" fields, List.find_map (fun key -> List.assoc_opt key fields) [ "anyOf"; "oneOf" ]) with
      | Some (`List ([ only; `String "null" ] | [ `String "null"; only ])), _ -> `Assoc (("type", only) :: beside)
      | _, Some (`List options) when List.exists null options -> (
          match List.filter (fun option -> not (null option)) options with [ `Assoc only ] -> `Assoc (only @ beside) | _ -> property)
      | _, _ -> property)
  | _ -> property
