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
                 arguments = (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed (List.map (fun (key, value) -> (key, Derived.Foreign.taken value)) (List.filter_map argument rest))) :> Yojson.Safe.t);
               })
           (String.index_opt target '.'))
  | _ -> None

type names = { reserved : string list; present : string list }

let written hub ~project ~layer ~names order =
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
  let standing name =
    let text = Layer.Name.to_string name in
    match (List.mem text names.reserved, List.mem text names.present) with
    | true, _ -> `Taken
    | false, true -> `Exists
    | false, false -> `Free
  in
  let named wanted fallback =
    match wanted with
    | Some wanted -> (
        match Option.map (fun name -> (name, standing name)) (Layer.Name.parsed wanted) with
        | None -> Error (`Blueprint (Name_invalid wanted))
        | Some (_, `Taken) -> Error (`Blueprint (Name_reserved wanted))
        | Some (name, `Exists) -> Error (`Blueprint (Exists (Layer.Name.widget name)))
        | Some (name, `Free) -> Ok name)
    | None ->
        let rec numbered n =
          let written = if n = 1 then fallback else fallback ^ string_of_int n in
          Option.fold ~none:(Error (`Blueprint (Name_invalid written)))
            ~some:(fun name -> match standing name with `Free -> Ok name | `Taken | `Exists -> numbered (n + 1))
            (Layer.Name.parsed written)
        in
        numbered 1
  in
  let write name imports main =
    let source =
      Elm_source.File.print
        {
          name = Elm_source.Module_name.known (Layer.Name.to_string name);
          exposing = Only (Elm_source.Build.exposed_value "main", []);
          doc = None;
          imports = List.map (fun name -> { Elm_source.Import.name; alias = None; exposing = None }) imports;
          declarations = [ Value { doc = None; annotation = None; name = Elm_source.Lower.known "main"; arguments = []; body = main } ];
        }
    in
    Lwt.map
      (Result.fold ~ok:(fun () -> Ok (Layer.Name.widget name)) ~error:(fun (`Layer _) -> Error (`Blueprint (Unwritable (Layer.Name.widget name)))))
      (Layer.written layer name source)
  in
  match order with
  | Bus { name; source } ->
      Option.fold
        ~none:(Lwt.return_error (`Blueprint (No_source source)))
        ~some:(fun source ->
          Result.fold ~error:Lwt.return_error
            ~ok:(fun name ->
              write name [ Elm_source.Module_name.known "Auto" ]
                (Elm_source.Build.apply (Elm_source.Build.value "Auto" "bus") [ String (humanized source); String source ]))
            (named name ("Bus" ^ String.capitalize_ascii source)))
        (List.find_opt (fun known -> known = source) (List.map fst (Rows.sources ~standing:(fun _ -> Standing.Here) []) @ [ "integrations" ]))
  | Tool { name; integration; tool; arguments } ->
      Result.fold ~error:Lwt.return_error
        ~ok:(fun (reach : Integration.Hub.reach) ->
          let fields = Integration.Form.of_schema reach.tool.schema in
          let given = Result.fold ~ok:(fun (Derived.Keyed.Keyed given) -> List.map (fun (key, value) -> (key, Derived.Foreign.given value)) given) ~error:(fun _ -> []) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments) in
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
          let open Elm_source in
          let auto name first arguments = Build.apply (Build.value "Auto" name) (Expr.String first :: arguments) in
          let argument (field : Integration.Form.t) =
            let key = field.name in
            let value =
              match (Option.fold ~none:field.default ~some:Option.some (List.assoc_opt key given), key, field.need) with
              | None, "path", Required -> Option.map (fun file -> `String file) (List.nth_opt (Lazy.force sources) 0)
              | value, _, _ -> value
            in
            let just number = Build.apply (Build.constructor "Just") [ number ] in
            let made =
              match (field.kind, value) with
              | Choice options, _ -> auto "choice" key [ List (List.map (fun option -> Expr.String option) options); String (Option.fold ~none:"" ~some:shown value) ]
              | Text, _ when List.mem key plan.queries -> auto "query" key [ String (Option.fold ~none:"" ~some:shown value) ]
              | Text, _ -> auto "text" key [ String (Option.fold ~none:"" ~some:shown value) ]
              | Number, Some (`Int n) -> auto "number" key [ just (Int n) ]
              | Number, Some (`Float n) ->
                  auto "number" key [ Option.fold ~none:(Build.constructor "Nothing") ~some:(fun n -> just (Float n)) (Expr.Finite.of_float n) ]
              | Number, _ -> auto "number" key [ Build.constructor "Nothing" ]
              | Toggle, Some (`Bool true) -> auto "toggle" key [ Build.constructor ~qualifier:"Widget" "On" ]
              | Toggle, _ -> auto "toggle" key [ Build.constructor ~qualifier:"Widget" "Off" ]
              | Strings, (None | Some (`List _)) ->
                  auto "values" key [ List (List.map (fun item -> Expr.String (shown item)) (Option.fold ~none:[] ~some:(function `List items -> items | _ -> []) value)) ]
              | (Strings | Json), _ -> auto "json" key [ String (Option.fold ~none:"" ~some:Yojson.Safe.to_string value) ]
            in
            match field.need with Required -> Build.apply (Build.value "Auto" "required") [ made ] | Optional -> made
          in
          let across = match plan.layout with Across key -> Some key | Listen | Act -> None in
          let lines =
            List.map argument
              (List.filter
                 (fun (field : Integration.Form.t) ->
                   Some field.name <> across && not (List.mem field.name plan.hidden && not (List.mem_assoc field.name given)))
                 fields)
            @ List.map
                (fun (key, value) -> auto "json" key [ String (Yojson.Safe.to_string value) ])
                (List.filter
                   (fun (key, _) -> Some key <> across && not (List.exists (fun (field : Integration.Form.t) -> field.name = key) fields))
                   given)
          in
          Result.fold ~error:Lwt.return_error
            ~ok:(fun name ->
              Result.fold
                ~error:(fun _ -> Lwt.return_error (`Blueprint (Unwritable (Layer.Name.widget name))))
                ~ok:(fun (qualifier, call) ->
                  let fed = Expr.Value (qualifier, Lower.known (Lower.to_string call ^ "Feed")) in
                  write name [ Module_name.known "Auto"; qualifier; Module_name.known "Widget" ]
                    (match plan.layout with
                    | Listen -> auto "tool" plan.title [ List lines; fed ]
                    | Act -> auto "action" plan.title [ List lines; Value (qualifier, call) ]
                    | Across key ->
                        auto "across" plan.title
                          [
                            String key;
                            List
                              (List.map
                                 (fun item -> Expr.String item)
                                 (match List.assoc_opt key given with
                                 | Some (`String text) -> List.filter (fun item -> item <> "") (List.map String.trim (String.split_on_char ',' text))
                                 | Some (`List items) -> List.map shown items
                                 | Some _ | None -> List.filteri (fun index _ -> index < 5) (Lazy.force sources)));
                            List lines;
                            fed;
                          ]))
                (Result.bind (Module_name.of_string reach.module_name) (fun qualifier ->
                     Result.map (fun call -> (qualifier, call)) (Lower.of_string reach.call))))
            (named name plan.fallback))
        (Integration.Hub.tool hub ~integration ~tool)

let problem : _ -> Protocol.problem = function
  | `Blueprint (Name_invalid name) -> Widget_name_invalid { name }
  | `Blueprint (Name_reserved name) -> Widget_name_reserved { name }
  | `Blueprint (Exists widget) -> Widget_exists { widget }
  | `Blueprint (Unwritable widget) -> Widget_unwritable { widget }
  | `Blueprint (No_source source) -> Source_unknown { source }
  | `Hub (Integration.Hub.No_integration integration) -> Integration_unknown { integration }
  | `Hub (Integration.Hub.Not_connected integration) -> Integration_unavailable { integration }
  | `Hub (Integration.Hub.No_tool { integration; tool }) -> Tool_unknown { integration; tool }
