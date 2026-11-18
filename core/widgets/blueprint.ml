(** What a person asked a widget to be made from. *)
type order =
  | Tool of { name : string option; integration : string; tool : string; arguments : Yojson.Safe.t }
  | Bus of { name : string option; source : string }

(** How a template lays a tool out: its live data, one source per value of an argument, or a call run by hand. *)
type layout = Listen | Across of string | Act

(** A template for one tool: title, default name, layout, live-query arguments and arguments left out. *)
type plan = { title : string; fallback : string; layout : layout; queries : string list; hidden : string list }

(** Why a widget was not written, with what was asked for. *)
type rejection =
  | Name_invalid of string
  | Name_reserved of string
  | Exists of Protocol.widget_id
  | No_source of string
  | Unwritable of Protocol.widget_id

let tool ~name ~integration ~tool arguments = Tool { name; integration; tool; arguments }
let bus ~name ~source = Bus { name; source }

let asked text =
  let buffer = Buffer.create 16 in
  let flushed words =
    if Buffer.length buffer = 0 then words
    else
      let word = Buffer.contents buffer in
      Buffer.clear buffer;
      word :: words
  in
  let rec split at quoting words =
    if at = String.length text then List.rev (flushed words)
    else
      match (text.[at], quoting) with
      | '"', `Plain ->
          Buffer.add_char buffer '"';
          split (at + 1) `Quoted words
      | '"', `Quoted ->
          Buffer.add_char buffer '"';
          split (at + 1) `Plain words
      | '\\', `Quoted when at + 1 < String.length text ->
          Buffer.add_char buffer '\\';
          Buffer.add_char buffer text.[at + 1];
          split (at + 2) `Quoted words
      | (' ' | '\t'), `Plain -> split (at + 1) `Plain (flushed words)
      | c, _ ->
          Buffer.add_char buffer c;
          split (at + 1) quoting words
  in
  let argument word =
    Option.map
      (fun at ->
        let value = String.sub word (at + 1) (String.length word - at - 1) in
        ( String.sub word 0 at,
          match Yojson.Safe.from_string value with exception Yojson.Json_error _ -> `String value | json -> json ))
      (String.index_opt word '=')
  in
  match split 0 `Plain [] with
  | ("widget" | "Widget") :: "from" :: target :: rest ->
      Some
        (Option.fold
           ~none:(Bus { name = None; source = target })
           ~some:(fun dot ->
             Tool
               {
                 name = None;
                 integration = String.sub target 0 dot;
                 tool = String.sub target (dot + 1) (String.length target - dot - 1);
                 arguments = `Assoc (List.filter_map argument rest);
               })
           (String.index_opt target '.'))
  | _ -> None

let written hub ~project ~taken order =
  let folder = Filename.concat project "widgets" in
  let path name = Filename.concat folder (name ^ ".elm") in
  let elm_string text =
    let buffer = Buffer.create (String.length text + 2) in
    Buffer.add_char buffer '"';
    String.iter
      (function
        | '"' -> Buffer.add_string buffer "\\\""
        | '\\' -> Buffer.add_string buffer "\\\\"
        | '\n' -> Buffer.add_string buffer "\\n"
        | '\r' -> Buffer.add_string buffer "\\r"
        | '\t' -> Buffer.add_string buffer "\\t"
        | c when Char.code c < 0x20 -> Buffer.add_string buffer (Printf.sprintf "\\u{%04X}" (Char.code c))
        | c -> Buffer.add_char buffer c)
      text;
    Buffer.add_char buffer '"';
    Buffer.contents buffer
  in
  let listed items = match items with [] -> "[]" | _ -> "[ " ^ String.concat ", " items ^ " ]" in
  let humanized name =
    let buffer = Buffer.create (String.length name + 8) in
    String.iteri
      (fun at c ->
        match ((if at = 0 then ' ' else name.[at - 1]), c) with
        | _, ('_' | '-' | '.') -> Buffer.add_char buffer ' '
        | ('a' .. 'z' | '0' .. '9'), 'A' .. 'Z' ->
            Buffer.add_char buffer ' ';
            Buffer.add_char buffer (Char.lowercase_ascii c)
        | _, c -> Buffer.add_char buffer (Char.lowercase_ascii c))
      name;
    String.capitalize_ascii (String.trim (Buffer.contents buffer))
  in
  let standing name = if List.mem name taken then `Taken else if Sys.file_exists (path name) then `Exists else `Free in
  let named wanted fallback =
    match wanted with
    | Some wanted -> (
        let identifier =
          match List.of_seq (String.to_seq wanted) with
          | 'A' .. 'Z' :: rest
            when List.length rest < 64
                 && List.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) rest ->
              Some wanted
          | _ -> None
        in
        match Option.map standing identifier with
        | None -> Error (`Blueprint (Name_invalid wanted))
        | Some `Taken -> Error (`Blueprint (Name_reserved wanted))
        | Some `Exists -> Error (`Blueprint (Exists (Protocol.Widget_id wanted)))
        | Some `Free -> Ok wanted)
    | None ->
        let rec numbered n =
          let name = if n = 1 then fallback else fallback ^ string_of_int n in
          match standing name with `Free -> name | `Taken | `Exists -> numbered (n + 1)
        in
        Ok (numbered 1)
  in
  let write name imports main =
    let source =
      String.concat "\n"
        ([ Printf.sprintf "module %s exposing (main)" name; "" ]
        @ List.map (fun imported -> "import " ^ imported) imports
        @ [ ""; ""; "main ="; main; "" ])
    in
    match
      begin
        if not (Sys.file_exists folder) then Sys.mkdir folder 0o755;
        Out_channel.with_open_bin (path name ^ ".part") (fun channel -> output_string channel source);
        Sys.rename (path name ^ ".part") (path name)
      end
    with
    | () -> Ok (Protocol.Widget_id name)
    | exception Sys_error _ -> Error (`Blueprint (Unwritable (Protocol.Widget_id name)))
  in
  match order with
  | Bus { name; source } ->
      Option.fold
        ~none:(Error (`Blueprint (No_source source)))
        ~some:(fun source ->
          Result.bind
            (named name ("Bus" ^ String.capitalize_ascii source))
            (fun name ->
              write name [ "Auto" ] (Printf.sprintf "    Auto.bus %s %s" (elm_string (humanized source)) (elm_string source))))
        (List.find_opt (fun known -> known = source) (List.map fst (Rows.sources []) @ [ "integrations" ]))
  | Tool { name; integration; tool; arguments } ->
      Result.bind (Integration.Hub.tool hub ~integration ~tool)
        (fun (reach : Integration.Hub.reach) ->
          let open Yojson.Safe.Util in
          let properties = Option.value ~default:[] (to_option to_assoc (member "properties" reach.tool.schema)) in
          let needed = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "required" reach.tool.schema))) in
          let given = Option.value ~default:[] (to_option to_assoc arguments) in
          let sources =
            lazy
              (List.filter
                 (fun file -> List.mem (Filename.extension file) [ ".ml"; ".mli"; ".ts"; ".tsx"; ".js"; ".py"; ".c"; ".cpp"; ".h" ])
                 (Workspace.list (Workspace.at project) ~query:""))
          in
          let plan =
            match (integration, tool) with
            | "lsp", "lsp_diagnostics" -> { title = "Problems"; fallback = "Problems"; layout = Across "path"; queries = []; hidden = [ "text" ] }
            | "lsp", "lsp_document_symbols" -> { title = "Outline"; fallback = "Outline"; layout = Listen; queries = []; hidden = [ "text" ] }
            | "lsp", "lsp_references" -> { title = "References"; fallback = "References"; layout = Listen; queries = []; hidden = [ "text" ] }
            | "debug", "debug_state" -> { title = "Debugger"; fallback = "DebugState"; layout = Listen; queries = []; hidden = [ "session" ] }
            | "debug", "debug_output" -> { title = "Debug console"; fallback = "DebugConsole"; layout = Listen; queries = []; hidden = [ "session" ] }
            | "debug", "debug_breakpoints" -> { title = "Breakpoints"; fallback = "Breakpoints"; layout = Listen; queries = []; hidden = [] }
            | "lsp", "lsp_workspace_symbols" ->
                { title = "Workspace symbols"; fallback = "WorkspaceSymbols"; layout = Listen; queries = [ "query" ]; hidden = [] }
            | "tests", "tests_results" -> { title = "Test results"; fallback = "TestResults"; layout = Listen; queries = []; hidden = [] }
            | "tests", "tests_runs" -> { title = "Test runs"; fallback = "TestRuns"; layout = Listen; queries = []; hidden = [] }
            | _ ->
                let size = String.length reach.module_name in
                let rest =
                  if
                    String.length reach.call > size
                    && String.lowercase_ascii (String.sub reach.call 0 size) = String.lowercase_ascii reach.module_name
                    && Char.uppercase_ascii reach.call.[size] = reach.call.[size]
                  then String.sub reach.call size (String.length reach.call - size)
                  else reach.call
                in
                {
                  title = reach.title ^ " · " ^ humanized rest;
                  fallback = reach.module_name ^ String.capitalize_ascii (String.concat "" (String.split_on_char '_' rest));
                  layout = (match reach.tool.access with Reads -> Listen | Changes -> Act);
                  queries = [];
                  hidden = [];
                }
          in
          let shown = function `String text -> text | `Null -> "" | other -> Yojson.Safe.to_string other in
          let number value =
            let text = if Float.is_integer value then Printf.sprintf "%.0f" value else Printf.sprintf "%.15g" value in
            if value < 0. then "(" ^ text ^ ")" else text
          in
          let argument (key, property) =
            let value =
              match (Option.fold ~none:(match member "default" property with `Null -> None | found -> Some found) ~some:Option.some (List.assoc_opt key given), key) with
              | None, "path" when List.mem key needed -> Option.map (fun file -> `String file) (List.nth_opt (Lazy.force sources) 0)
              | value, _ -> value
            in
            let made =
              match (to_string_option (member "type" property), member "enum" property, value) with
              | _, `List options, _ ->
                  Printf.sprintf "Auto.choice %s %s %s" (elm_string key)
                    (listed (List.map (fun option -> elm_string (shown option)) options))
                    (elm_string (Option.fold ~none:"" ~some:shown value))
              | Some "string", _, _ when List.mem key plan.queries ->
                  Printf.sprintf "Auto.query %s %s" (elm_string key) (elm_string (Option.fold ~none:"" ~some:shown value))
              | Some "string", _, _ -> Printf.sprintf "Auto.text %s %s" (elm_string key) (elm_string (Option.fold ~none:"" ~some:shown value))
              | Some ("integer" | "number"), _, Some (`Int n) -> Printf.sprintf "Auto.number %s (Just %s)" (elm_string key) (number (float_of_int n))
              | Some ("integer" | "number"), _, Some (`Float n) -> Printf.sprintf "Auto.number %s (Just %s)" (elm_string key) (number n)
              | Some ("integer" | "number"), _, _ -> Printf.sprintf "Auto.number %s Nothing" (elm_string key)
              | Some "boolean", _, Some (`Bool true) -> Printf.sprintf "Auto.toggle %s Widget.On" (elm_string key)
              | Some "boolean", _, _ -> Printf.sprintf "Auto.toggle %s Widget.Off" (elm_string key)
              | Some "array", _, (None | Some (`List _)) when to_string_option (member "type" (member "items" property)) = Some "string" ->
                  Printf.sprintf "Auto.values %s %s" (elm_string key)
                    (listed (List.map (fun item -> elm_string (shown item)) (Option.fold ~none:[] ~some:to_list value)))
              | _ -> Printf.sprintf "Auto.json %s %s" (elm_string key) (elm_string (Option.fold ~none:"" ~some:Yojson.Safe.to_string value))
            in
            if List.mem key needed then "Auto.required (" ^ made ^ ")" else made
          in
          let across = match plan.layout with Across key -> Some key | Listen | Act -> None in
          let lines =
            List.map argument
              (List.filter
                 (fun (key, _) ->
                   Some key <> across && not (List.mem key plan.hidden && not (List.mem_assoc key given)))
                 properties)
            @ List.map
                (fun (key, value) -> Printf.sprintf "Auto.json %s %s" (elm_string key) (elm_string (Yojson.Safe.to_string value)))
                (List.filter (fun (key, _) -> Some key <> across && not (List.mem_assoc key properties)) given)
          in
          let block =
            match lines with
            | [] -> "        []"
            | first :: rest -> String.concat "\n" ((("        [ " ^ first) :: List.map (fun line -> "        , " ^ line) rest) @ [ "        ]" ])
          in
          let called = reach.module_name ^ "." ^ reach.call in
          Result.bind (named name plan.fallback) (fun name ->
              write name [ "Auto"; reach.module_name; "Widget" ]
                (match plan.layout with
                | Listen -> Printf.sprintf "    Auto.tool %s\n%s\n        %sFeed" (elm_string plan.title) block called
                | Act -> Printf.sprintf "    Auto.action %s\n%s\n        %s" (elm_string plan.title) block called
                | Across key ->
                    Printf.sprintf "    Auto.across %s\n        %s\n        %s\n%s\n        %sFeed" (elm_string plan.title) (elm_string key)
                      (listed
                         (List.map elm_string
                            (match List.assoc_opt key given with
                            | Some (`String text) -> List.filter (fun item -> item <> "") (List.map String.trim (String.split_on_char ',' text))
                            | Some (`List items) -> List.map shown items
                            | Some _ | None -> List.filteri (fun index _ -> index < 5) (Lazy.force sources))))
                      block called)))

let replied result =
  Result.fold
    ~ok:(fun widget -> Protocol.Info { info = Widget_created { widget } })
    ~error:(fun error ->
      Protocol.Problem
        {
          problem =
            (match error with
            | `Blueprint (Name_invalid name) -> Widget_name_invalid { name }
            | `Blueprint (Name_reserved name) -> Widget_name_reserved { name }
            | `Blueprint (Exists widget) -> Widget_exists { widget }
            | `Blueprint (Unwritable widget) -> Widget_unwritable { widget }
            | `Blueprint (No_source source) -> Source_unknown { source }
            | `Hub (Integration.Hub.No_integration integration) -> Integration_unknown { integration }
            | `Hub (Integration.Hub.Not_connected integration) -> Integration_unavailable { integration }
            | `Hub (Integration.Hub.No_tool { integration; tool }) -> Tool_unknown { integration; tool });
        })
    result
