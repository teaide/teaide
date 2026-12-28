type entry = { call : string; mcp : string; tool : Client.tool }
type t = entry list
type error = No_name | Unknown of string | Not_an_object of string

let call_name ~module_name tool = String.lowercase_ascii module_name ^ "." ^ tool

let of_integrations ?(beside = []) integrations =
  let safe = String.map (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' -> c | _ -> '_') in
  List.fold_left
    (fun kept (module_name, (tool : Client.tool)) ->
      let entry = { call = call_name ~module_name tool.name; mcp = safe (String.lowercase_ascii module_name) ^ "__" ^ safe tool.name; tool } in
      match List.exists (fun known -> known.mcp = entry.mcp) kept with true -> kept | false -> kept @ [ entry ])
    beside
    (List.concat_map (fun (module_name, tools) -> List.map (fun tool -> (module_name, tool)) tools) integrations)

let beside integration t = of_integrations ~beside:t [ integration ]

let entries t = t

let keeping ~modules t =
  List.filter (fun entry -> List.exists (fun module_name -> String.starts_with ~prefix:(String.lowercase_ascii module_name ^ ".") entry.call) modules) t

let barring ~calls t = List.filter (fun entry -> not (List.mem entry.call calls)) t

(** The schema of a tool that says none. *)
type bare = { type_ : word [@key "type"] }

and word = Object [@name "object"] [@@deriving to_json] [@@compact_variants]

let listed entry =
  {
    Mcp_wire.Tool.name = entry.mcp;
    description = Some entry.tool.about;
    input_schema =
      Some
        (Result.fold ~ok:(fun _ -> Derived.Foreign.taken entry.tool.schema) ~error:(fun (`Derived _) -> Derived.Foreign.Foreign (bare_to_json { type_ = Object }))
           (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) entry.tool.schema));
    output_schema = None;
    annotations = Some { read_only_hint = Some (match entry.tool.access with Client.Reads -> true | Changes -> false) };
  }

let called t (call : Mcp_wire.Call.t) =
  Option.fold ~none:(Error No_name)
    ~some:(fun name ->
      Option.fold ~none:(Error (Unknown name))
        ~some:(fun entry ->
          Option.fold ~none:(Ok (entry, Derived.no_fields))
            ~some:(fun arguments ->
              Result.fold ~ok:(fun _ -> Ok (entry, Derived.Foreign.given arguments)) ~error:(fun (`Derived _) -> Error (Not_an_object name))
                (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments))
            call.arguments)
        (List.find_opt (fun entry -> entry.mcp = name) t))
    call.name
