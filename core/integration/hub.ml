(** Where one integration's connection stands. *)
type link =
  | Starting
  | Ready of { client : Client.t; tools : Client.tool list; device : Device.t }
  | Failed of string
  | Disabled of string

type entry = { config : Config.t; mutable link : link }

(** A source a widget listens to: one tool of one integration, with its arguments. *)
type source = { integration : string; tool : string; arguments : Yojson.Safe.t }

(** Why a tool cannot be reached, with what was asked for. *)
type missing = No_integration of string | Not_connected of string | No_tool of { integration : string; tool : string }

(** A tool as a widget reaches it: its integration's title, the module and function it is called through, and what MCP says of it. *)
type reach = { title : string; module_name : string; call : string; tool : Client.tool }

type t = {
  entries : entry list;
  cache : (string, Yojson.Safe.t) Hashtbl.t;
  wanted : (string, source) Hashtbl.t;
  generation : int ref;
  signal : unit Lwt_condition.t;
}

let near executable =
  let rec build dir =
    if Filename.basename dir = "_build" then Some (List.fold_left Filename.concat dir [ "install"; "default"; "bin" ])
    else if Filename.dirname dir = dir then None
    else build (Filename.dirname dir)
  in
  let dir = Filename.dirname executable in
  dir :: Option.to_list (build dir)

let clipped text limit =
  if String.length text <= limit then text
  else
    let rec boundary i = if i > 0 && Char.code text.[i] land 0xC0 = 0x80 then boundary (i - 1) else i in
    String.sub text 0 (boundary limit) ^ "…"

let module_name name =
  String.concat "" (List.map String.capitalize_ascii (String.split_on_char '_' (String.map (fun c -> if c = '-' then '_' else c) name)))

let function_name tool =
  let words = List.filter (fun word -> word <> "") (String.split_on_char '_' (String.map (fun c -> if c = '-' || c = '.' then '_' else c) tool)) in
  let joined = String.concat "" (List.mapi (fun i word -> if i = 0 then String.uncapitalize_ascii word else String.capitalize_ascii word) words) in
  if List.mem joined [ "type"; "module"; "if"; "then"; "else"; "case"; "of"; "let"; "in"; "import"; "exposing"; "as"; "port"; "where" ] then joined ^ "_"
  else joined

let generated (config : Config.t) (tools : (Client.tool * Yojson.Safe.t option) list) =
  let lower = String.lowercase_ascii (module_name config.name) in
  let described ((tool : Client.tool), example) =
    let open Yojson.Safe.Util in
    let required = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "required" tool.schema))) in
    let fields =
      List.map
        (fun (key, field) ->
          Printf.sprintf "    %s : %s%s%s" key
            (Option.value ~default:"any" (to_string_option (member "type" field)))
            (if List.mem key required then "" else " (необязательно)")
            (Option.fold ~none:"" ~some:(fun about -> " — " ^ about) (to_string_option (member "description" field))))
        (Option.value ~default:[] (to_option to_assoc (member "properties" tool.schema)))
    in
    String.concat "\n"
      ([ tool.about; ""; (match tool.access with Reads -> "Только читает." | Changes -> "Меняет данные: человек подтверждает вызов."); "Аргументы (Encode.object):" ]
      @ (if fields = [] then [ "    нет" ] else fields)
      @ Option.fold ~none:[]
          ~some:(fun example ->
            let text = Yojson.Safe.to_string example in
            let cut = clipped text 900 in
            let safe = Buffer.create (String.length cut) in
            String.iteri
              (fun i c ->
                Buffer.add_char safe c;
                if i + 1 < String.length cut && ((c = '-' && cut.[i + 1] = '}') || (c = '{' && cut.[i + 1] = '-')) then Buffer.add_char safe ' ')
              cut;
            [ "Пример ответа (Decode.Value):"; "    " ^ Buffer.contents safe ])
          example)
  in
  let functions =
    List.concat_map
      (fun (((tool : Client.tool), _) as described_tool) ->
        let name = function_name tool.name and call = lower ^ "." ^ tool.name in
        let action =
          Printf.sprintf "{-| %s\n-}\n%s : Encode.Value -> Task String Decode.Value\n%s arguments =\n    Elm.Kernel.Agent.call %S arguments\n"
            (described described_tool) name name call
        in
        let feed =
          Printf.sprintf
            "{-| Живые данные %s: приходят снова, когда меняются.\n-}\n%sFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg\n%sFeed arguments toMsg =\n    Live.listen (%S ++ Encode.encode 0 arguments) toMsg\n"
            name name name
            ("mcp:" ^ config.name ^ "/" ^ tool.name ^ "?")
        in
        match tool.access with Reads -> [ (name, action); (name ^ "Feed", feed) ] | Changes -> [ (name, action) ])
      tools
  in
  let source =
    Printf.sprintf "module %s exposing (%s)\n\n{-| %s (%s): вызовы интеграции через MCP.\n-}\n\nimport Agent exposing (Task)\nimport Json.Decode as Decode\nimport Json.Encode as Encode\nimport Live\n\n\n%s"
      (module_name config.name)
      (String.concat ", " (List.map fst functions))
      config.title config.category
      (String.concat "\n\n" (List.map snd functions))
  in
  Device.hosted ~name:(module_name config.name) ~source
    ~calls:
      (List.map
         (fun ((tool : Client.tool), _) ->
           ( lower ^ "." ^ tool.name,
             match tool.access with
             | Reads -> Value.Pure
             | Changes -> Value.Irreversible { question = config.name ^ ": " ^ tool.name; declined = Value.V_string "Человек не разрешил вызов." } ))
         tools)

let parsed name =
  match String.index_opt name ':' with
  | Some 3 when String.sub name 0 3 = "mcp" -> (
      let rest = String.sub name 4 (String.length name - 4) in
      match String.index_opt rest '/' with
      | None -> None
      | Some slash ->
          let integration = String.sub rest 0 slash and after = String.sub rest (slash + 1) (String.length rest - slash - 1) in
          let tool, arguments =
            match String.index_opt after '?' with
            | None -> (after, `Assoc [])
            | Some q -> (
                ( String.sub after 0 q,
                  match Yojson.Safe.from_string (String.sub after (q + 1) (String.length after - q - 1)) with
                  | exception Yojson.Json_error _ -> `Assoc []
                  | json -> json ))
          in
          Some { integration; tool; arguments })
  | _ -> None

let summary t =
  `List
    (List.map
       (fun entry ->
         let state, note, tools =
           match entry.link with
           | Starting -> ("starting", "подключается", [])
           | Ready { tools; _ } -> ("ready", "", tools)
           | Failed reason -> ("failed", reason, [])
           | Disabled reason -> ("off", reason, [])
         in
         `Assoc
           [
             ("name", `String entry.config.name);
             ("title", `String entry.config.title);
             ("category", `String entry.config.category);
             ("mode", `String (match entry.config.use with Demo _ -> "demo" | Live _ -> "live" | Off _ -> "off"));
             ("state", `String state);
             ("note", `String note);
             ("module", `String (module_name entry.config.name));
             ("needs", `List (List.map (fun need -> `String need) entry.config.live.needs));
             ("reach", `String entry.config.live.reach);
             ("docs", `String entry.config.live.docs);
             ( "tools",
               `List
                 (List.map
                    (fun (tool : Client.tool) ->
                      `Assoc
                        [
                          ("name", `String tool.name);
                          ("about", `String tool.about);
                          ("access", `String (match tool.access with Reads -> "reads" | Changes -> "changes"));
                        ])
                    tools) );
           ])
       t.entries)

let fetch t name source =
  match List.find_opt (fun entry -> entry.config.name = source.integration) t.entries with
  | Some { link = Ready { client; _ }; _ } ->
      Lwt.map
        (fun result ->
          let value = Result.fold ~ok:Fun.id ~error:(fun reason -> `Assoc [ ("error", `String reason) ]) result in
          if Hashtbl.find_opt t.cache name <> Some value then begin
            Hashtbl.replace t.cache name value;
            Lwt_condition.broadcast t.signal ()
          end)
        (Client.call client source.tool source.arguments)
  | Some _ | None -> Lwt.return_unit

let start ~project ~path =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let file = List.fold_left Filename.concat project [ ".teaide"; "integrations.json" ] in
  let catalog () =
    List.find_map
      (fun dir ->
        let program = Filename.concat dir "teaide-mcp" in
        if Sys.file_exists program then
          let channel = Unix.open_process_args_in program [| program; "catalog" |] in
          let text = In_channel.input_all channel in
          ignore (Unix.close_process_in channel);
          Some text
        else None)
      path
  in
  if not (Sys.file_exists file) then
    Option.iter
      (fun text ->
        if not (Sys.file_exists (Filename.dirname file)) then Sys.mkdir (Filename.dirname file) 0o755;
        Out_channel.with_open_bin file (fun channel -> output_string channel text))
      (catalog ());
  let configs =
    match Yojson.Safe.from_file file with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> Result.value ~default:[] (Config.parse json)
  in
  let t =
    {
      entries =
        List.map (fun (config : Config.t) -> { config; link = (match config.use with Off reason -> Disabled reason | Demo _ | Live _ -> Starting) }) configs;
      cache = Hashtbl.create 32;
      wanted = Hashtbl.create 32;
      generation = ref 0;
      signal = Lwt_condition.create ();
    }
  in
  let settle entry link =
    entry.link <- link;
    incr t.generation;
    Lwt_condition.broadcast t.signal ()
  in
  List.iter
    (fun entry ->
      match entry.config.use with
      | Off _ -> ()
      | Demo transport | Live transport ->
          Lwt.async (fun () ->
              Lwt.catch
                (fun () ->
                  Lwt.bind (Client.connect ~cwd:project ~path transport)
                    (function
                      | Error reason -> Lwt.return (settle entry (Failed reason))
                      | Ok (client, tools) ->
                          let rec shortened json =
                            match json with
                            | `List items -> `List (List.map shortened (List.filteri (fun i _ -> i < 2) items))
                            | `Assoc fields -> `Assoc (List.map (fun (key, value) -> (key, shortened value)) fields)
                            | `String text -> `String (clipped text 80)
                            | other -> other
                          in
                          let sampled (tool : Client.tool) =
                            let open Yojson.Safe.Util in
                            match (tool.access, member "required" tool.schema) with
                            | Reads, (`Null | `List []) ->
                                Lwt.map (fun result -> (tool, Option.map shortened (Result.to_option result))) (Client.call client tool.name (`Assoc []))
                            | _ -> Lwt.return (tool, None)
                          in
                          Lwt.map
                            (fun sampled ->
                              match generated entry.config sampled with
                              | Ok device -> settle entry (Ready { client; tools; device })
                              | Error reason -> settle entry (Failed ("модуль не собран: " ^ reason)))
                            (Lwt_list.map_p sampled tools)))
                (fun error -> Lwt.return (settle entry (Failed (Printexc.to_string error))))))
    t.entries;
  let rec refresh () =
    Lwt.bind (Lwt_unix.sleep 3.) (fun () ->
        Lwt.bind
          (Lwt_list.iter_p (fun (name, source) -> fetch t name source) (List.of_seq (Hashtbl.to_seq t.wanted)))
          refresh)
  in
  Lwt.async refresh;
  t

let devices t = List.filter_map (fun entry -> match entry.link with Ready { device; _ } -> Some device | _ -> None) t.entries
let generation t = !(t.generation)

let read t names =
  ("integrations", summary t)
  :: List.filter_map
       (fun name ->
         Option.map
           (fun source ->
             if not (Hashtbl.mem t.wanted name) then begin
               Hashtbl.replace t.wanted name source;
               Lwt.async (fun () -> fetch t name source)
             end;
             (name, Option.value ~default:`Null (Hashtbl.find_opt t.cache name)))
           (parsed name))
       names

let keep t names =
  Hashtbl.filter_map_inplace (fun name source -> if List.mem name names then Some source else None) t.wanted;
  Hashtbl.filter_map_inplace (fun name value -> if Hashtbl.mem t.wanted name then Some value else None) t.cache

let tool t ~integration ~tool =
  match List.find_opt (fun entry -> entry.config.name = integration) t.entries with
  | None -> Error (`Hub (No_integration integration))
  | Some { config; link = Ready { tools; _ } } ->
      Option.to_result ~none:(`Hub (No_tool { integration; tool }))
        (Option.map
           (fun (found : Client.tool) ->
             { title = config.title; module_name = module_name config.name; call = function_name found.name; tool = found })
           (List.find_opt (fun (known : Client.tool) -> known.name = tool) tools))
  | Some { link = Starting | Failed _ | Disabled _; _ } -> Error (`Hub (Not_connected integration))

let call t ~integration ~tool arguments =
  match List.find_opt (fun entry -> entry.config.name = integration) t.entries with
  | None -> Lwt.return_error ("Нет интеграции " ^ integration)
  | Some { link = Ready { client; tools; _ }; _ } ->
      Lwt.map
        (fun result ->
          (match List.find_opt (fun (known : Client.tool) -> known.name = tool) tools with
          | Some { access = Changes; _ } ->
              Lwt.async (fun () ->
                  Lwt_list.iter_p
                    (fun (name, (source : source)) -> if source.integration = integration then fetch t name source else Lwt.return_unit)
                    (List.of_seq (Hashtbl.to_seq t.wanted)))
          | Some { access = Reads; _ } | None -> ());
          result)
        (Client.call client tool arguments)
  | Some { config; _ } -> Lwt.return_error (config.title ^ " сейчас не подключена.")

let answer t ~name argument =
  match String.index_opt name '.' with
  | None -> None
  | Some dot ->
      let lower = String.sub name 0 dot and tool = String.sub name (dot + 1) (String.length name - dot - 1) in
      Option.map
        (fun entry ->
          let arguments = match snd (Value.plain argument) with Value.V_json json -> json | _ -> `Assoc [] in
          Lwt.map
            (Result.fold ~ok:(fun json -> Ok (Value.V_json json)) ~error:(fun reason -> Error (Value.V_string reason)))
            (call t ~integration:entry.config.name ~tool arguments))
        (List.find_opt (fun entry -> String.lowercase_ascii (module_name entry.config.name) = lower) t.entries)

let consent t question =
  match String.index_opt question ':' with
  | None -> Device.Declines
  | Some colon -> (
      match List.find_opt (fun entry -> entry.config.name = String.sub question 0 colon) t.entries with
      | Some { config = { use = Demo _; _ }; _ } -> Device.Agrees
      | Some _ | None -> Device.Declines)

let changed t = Lwt_condition.wait t.signal

let connected t =
  let rec wait () =
    if List.exists (fun entry -> entry.link = Starting) t.entries then Lwt.bind (Lwt_condition.wait t.signal) wait else Lwt.return_unit
  in
  Lwt.pick [ wait (); Lwt_unix.sleep 10. ]
