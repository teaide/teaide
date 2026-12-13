type entry = { call : string; mcp : string; tool : Client.tool }
type t = entry list
type error = No_name | Unknown of string | Not_an_object of string

let call_name ~module_name tool = String.lowercase_ascii module_name ^ "." ^ tool

let of_integrations integrations =
  let safe = String.map (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' -> c | _ -> '_') in
  List.fold_left
    (fun kept (module_name, (tool : Client.tool)) ->
      let entry = { call = call_name ~module_name tool.name; mcp = safe (String.lowercase_ascii module_name) ^ "__" ^ safe tool.name; tool } in
      match List.exists (fun known -> known.mcp = entry.mcp) kept with true -> kept | false -> kept @ [ entry ])
    []
    (List.concat_map (fun (module_name, tools) -> List.map (fun tool -> (module_name, tool)) tools) integrations)

let entries t = t

let keeping ~modules t =
  List.filter (fun entry -> List.exists (fun module_name -> String.starts_with ~prefix:(String.lowercase_ascii module_name ^ ".") entry.call) modules) t

let listed entry =
  `Assoc
    [
      ("name", `String entry.mcp);
      ("description", `String entry.tool.about);
      ("inputSchema", match entry.tool.schema with `Assoc _ as schema -> schema | _ -> `Assoc [ ("type", `String "object") ]);
      ("annotations", `Assoc [ ("readOnlyHint", `Bool (entry.tool.access = Client.Reads)) ]);
    ]

let called t params =
  match params with
  | `Assoc fields -> (
      match (List.assoc_opt "name" fields, Option.value ~default:`Null (List.assoc_opt "arguments" fields)) with
      | Some (`String name), arguments ->
          Option.fold ~none:(Error (Unknown name))
            ~some:(fun entry ->
              match arguments with
              | `Null -> Ok (entry, `Assoc [])
              | `Assoc _ -> Ok (entry, arguments)
              | _ -> Error (Not_an_object name))
            (List.find_opt (fun entry -> entry.mcp = name) t)
      | (Some _ | None), _ -> Error No_name)
  | _ -> Error No_name
