open QCheck2
open Jsonkit.Primitives

let rec distinct (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `List items -> `List (List.map distinct items)
  | `Assoc members ->
      `Assoc
        (List.rev
           (List.fold_left (fun kept (key, value) -> if List.mem_assoc key kept then kept else (key, distinct value) :: kept) [] members))
  | scalar -> scalar

let document = Gen.map distinct Pbt.json

let rec block indent (json : Yojson.Safe.t) =
  let pad = String.make indent ' ' in
  let scalar json = Yojson.Safe.to_string json in
  match json with
  | `List (_ :: _ as items) ->
      String.concat ""
        (List.map
           (fun item ->
             match item with
             | `List (_ :: _) | `Assoc (_ :: _) -> pad ^ "-\n" ^ block (indent + 2) item
             | leaf -> pad ^ "- " ^ scalar leaf ^ "\n")
           items)
  | `Assoc (_ :: _ as members) ->
      String.concat ""
        (List.map
           (fun (key, value) ->
             match value with
             | `List (_ :: _) | `Assoc (_ :: _) -> pad ^ scalar (`String key) ^ ":\n" ^ block (indent + 2) value
             | leaf -> pad ^ scalar (`String key) ^ ": " ^ scalar leaf ^ "\n")
           members)
  | leaf -> pad ^ scalar leaf ^ "\n"

let parsed text =
  match Integration.Yaml.parse text with
  | Ok json -> json
  | Error (`Yaml error) -> Test.fail_reportf "%s" (Yojson.Basic.to_string (Integration.Yaml.error_to_json error))

let elm_upper name =
  name <> ""
  && (match name.[0] with 'A' .. 'Z' -> true | _ -> false)
  && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) name

let integration_name =
  Gen.(
    oneof
      [
        map (String.concat "") (list_size (int_range 1 4) (oneof_list [ "a"; "bus"; "my"; "api"; "-"; "_"; "9"; "json"; "x" ]));
        map String.lowercase_ascii (oneof_list Integration.Hub.reserved);
      ])

type edge = Left | Right of int [@@deriving json, jsonschema] [@@compact_variants]
type place = Quiet | Cover of { seconds : int } | Aside of string * edge list [@@deriving json, jsonschema] [@@compact_variants]
type asked = { place : place; many : place list; maybe : place option; [@option] note : string option [@option] } [@@deriving json, jsonschema]

let places =
  Gen.(
    oneof
      [
        pure Quiet;
        map (fun seconds -> Cover { seconds }) (int_range 0 600);
        map2 (fun name edges -> Aside (name, edges)) Pbt.key (list_size (int_range 0 3) (oneof [ pure Left; map (fun at -> Right at) (int_range 0 9) ]));
      ])

let schema =
  Gen.(
    map2
      (fun properties required -> `Assoc [ ("type", `String "object"); ("properties", `Assoc properties); ("required", required) ])
      (list_size (int_range 0 5) (pair Pbt.key Pbt.json))
      Pbt.json)

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"YAML reads any JSON text as that JSON" ~count ~print:Yojson.Safe.to_string document (fun json ->
          Yojson.Safe.equal (parsed (Yojson.Safe.to_string json)) json);
      Test.make ~name:"YAML reads block collections with quoted scalars as the same JSON" ~count ~print:(block 0) document (fun json ->
          Yojson.Safe.equal (parsed (block 0 json)) json || Test.fail_reportf "read %s" (Yojson.Safe.to_string (parsed (block 0 json))));
      Test.make ~name:"YAML answers any text with a document or a typed error" ~count ~print:(Printf.sprintf "%S")
        Gen.(map (String.concat "") (list_size (int_range 0 20) (oneof [ Pbt.utf8; oneof_list [ "- "; ": "; "\n  "; "&a "; "*a"; "|\n"; ">-\n"; "{"; "["; "'"; "\""; "#"; "---\n"; "? "; "!!str " ] ])))
        (fun text ->
          match Integration.Yaml.parse text with
          | Ok _ | Error (`Yaml _) -> true
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error));
      Test.make ~name:"an integration's module name is an Elm module name outside the reserved ones" ~count ~print:Fun.id integration_name
        (fun name ->
          let made = Integration.Hub.module_name name in
          String.for_all (fun c -> c = '-' || c = '_' || (c >= '0' && c <= '9')) (String.sub name 0 1)
          || (elm_upper made && not (List.mem made Integration.Hub.reserved))
          || Test.fail_reportf "module %S" made);
      Test.make ~name:"a tool's form has a field per property, whatever the schema holds" ~count ~print:Yojson.Safe.to_string schema
        (fun schema ->
          match Integration.Form.of_schema schema with
          | fields ->
              List.map (fun (field : Integration.Form.t) -> field.name) fields
              = List.map fst (Yojson.Safe.Util.to_assoc (Yojson.Safe.Util.member "properties" schema))
              && List.for_all (fun field -> match Integration.Form.json field with `Assoc _ -> true | _ -> false) fields
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error));
      Test.make ~name:"integrations.json of any shape parses or is refused, never raises" ~count ~print:Yojson.Safe.to_string
        Gen.(
          oneof
            [
              Pbt.json;
              map
                (fun entries -> `Assoc [ ("integrations", `List entries) ])
                (list_size (int_range 0 4)
                   (map
                      (fun members -> `Assoc (("name", `String "x") :: members))
                      (list_size (int_range 0 6)
                         (pair
                            (oneof_list [ "use"; "demo"; "live"; "command"; "args"; "env"; "url"; "auth"; "transport"; "spec"; "token"; "needs"; "title" ])
                            Pbt.json))));
            ])
        (fun json ->
          match Integration.Config.parse ~lookup:(fun _ -> None) json with
          | Ok _ | Error (`Config _) -> true
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error));
      Test.make ~name:"an OAuth grant the Keychain keeps reads back and is written byte for byte as it was" ~count ~print:Yojson.Safe.to_string
        Gen.(
          map
            (fun ((access, endpoint, resource, id), (refresh, secret, expires)) ->
              let optional key value = Option.fold ~none:[] ~some:(fun value -> [ (key, value) ]) value in
              `Assoc
                ([ ("access_token", `String access); ("token_endpoint", `String endpoint); ("resource", `String resource); ("client_id", `String id) ]
                @ optional "refresh_token" (Option.map (fun token -> `String token) refresh)
                @ optional "client_secret" (Option.map (fun secret -> `String secret) secret)
                @ optional "expires_at" (Option.map (fun at -> `Float at) expires)))
            (pair (quad Pbt.utf8 Pbt.utf8 Pbt.utf8 Pbt.utf8) (triple (option Pbt.utf8) (option Pbt.utf8) (option (float_range 0. 4e9)))))
        (fun json ->
          Option.fold ~none:false
            ~some:(fun grant -> Yojson.Safe.to_string (Integration.Oauth.json_of_grant grant) = Yojson.Safe.to_string json)
            (Integration.Oauth.grant_of_json json)
          || Test.fail_report "changed");
      Test.make ~name:"choosing how an integration is used changes its use and nothing else of the file" ~count ~print:Yojson.Safe.to_string
        Gen.(
          map
            (fun (before, entries, after) -> `Assoc ((("x", before) :: [ ("integrations", `List entries) ]) @ [ ("y", after) ]))
            (triple Pbt.json
               (list_size (int_range 1 4)
                  (map
                     (fun (name, members) -> `Assoc (("name", `String name) :: List.sort_uniq (fun (one, _) (other, _) -> compare one other) members))
                     (pair (oneof_list [ "a"; "b" ]) (list_size (int_range 0 4) (pair (oneof_list [ "use"; "demo"; "live"; "z" ]) (oneof [ Pbt.json; pure (`Assoc []) ]))))))
               Pbt.json))
        (fun json ->
          match Integration.Config.chosen ~name:"a" `Off json with
          | Error _ -> not (String.length (Yojson.Safe.to_string json) > 0 && List.exists (function `Assoc fields -> List.assoc_opt "name" fields = Some (`String "a") | _ -> false) (Yojson.Safe.Util.to_list (Yojson.Safe.Util.member "integrations" json)))
          | Ok written ->
              let unused = function `Assoc fields -> `Assoc (List.remove_assoc "use" fields) | other -> other in
              let entries json = List.map unused (Yojson.Safe.Util.to_list (Yojson.Safe.Util.member "integrations" json)) in
              entries written = entries json
              && List.remove_assoc "integrations" (Yojson.Safe.Util.to_assoc written) = List.remove_assoc "integrations" (Yojson.Safe.Util.to_assoc json)
              && List.for_all
                   (function `Assoc fields when List.assoc_opt "name" fields = Some (`String "a") -> List.assoc_opt "use" fields = Some (`String "off") | _ -> true)
                   (Yojson.Safe.Util.to_list (Yojson.Safe.Util.member "integrations" written))
              || Test.fail_reportf "%s" (Yojson.Safe.to_string written));
      Test.make ~name:"a traceparent prints back as it was read" ~count ~print:Fun.id
        Gen.(
          let hex length = map (String.concat "") (list_size (pure length) (map (Printf.sprintf "%x") (int_range 0 15))) in
          map3 (fun trace span flags -> Printf.sprintf "00-%s-%s-%s" trace span flags) (hex 32) (hex 16) (oneof_list [ "00"; "01" ]))
        (fun text ->
          match Telemetry.Context.of_traceparent text with
          | Some context -> Telemetry.Context.traceparent context = text
          | None -> String.sub text 3 32 = String.make 32 '0' || String.sub text 36 16 = String.make 16 '0' || Test.fail_report "refused");
      Test.make ~name:"a traceparent of any text is read or refused, never raises" ~count ~print:(Printf.sprintf "%S") Pbt.utf8 (fun text ->
          match Telemetry.Context.of_traceparent text with
          | Some _ | None -> true
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error));
      Test.make ~name:"an MCP server's tools become an API module or a refusal, whatever their names and schemas" ~count
        ~print:(fun tools -> String.concat ", " (List.map (fun (name, schema) -> name ^ " " ^ Yojson.Safe.to_string schema) tools))
        Gen.(list_size (int_range 0 4) (pair (oneof [ Pbt.key; oneof_list [ "get_user"; "get-user"; "type"; "list.items"; "2fa" ] ]) schema))
        (fun tools ->
          match
            Integration.Bridge.api ~module_name:"Sample" ~integration:"sample"
              (List.map (fun (name, schema) -> { Integration.Client.name; about = ""; access = Reads; schema; answer = None }) tools)
          with
          | Ok _ | Error _ -> true
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error));
      Test.make ~name:"every tool of an MCP server can be called from a widget, however the tools' names meet" ~count:(Pbt.count 60)
        ~print:(fun tools -> String.concat ", " (List.map fst tools))
        Gen.(
          let names = [ "list"; "listOptions"; "list_options"; "listOptions2"; "List"; "type"; "infix"; "2fa"; "api_err"; "call" ] in
          map
            (List.sort_uniq (fun (one, _) (other, _) -> String.compare one other))
            (list_size (int_range 1 5) (pair (oneof_list names) (oneof_list [ []; [ "q" ]; [ "q"; "type" ] ]))))
        (fun tools ->
          let tool (name, optional) : Integration.Client.tool =
            let text = `Assoc [ ("type", `String "string") ] in
            let schema = `Assoc [ ("type", `String "object"); ("properties", `Assoc (List.map (fun key -> (key, text)) optional)) ] in
            { name; about = ""; access = Reads; schema; answer = None }
          in
          match Integration.Bridge.api ~module_name:"Sample" ~integration:"sample" (List.map tool tools) with
          | Error report -> Test.fail_reportf "refused: %s" report
          | Ok api -> (
              let called (operation : Api.operation) =
                Printf.sprintf " |> andThen (\\_ -> Sample.%s%s)" operation.key
                  (Option.fold ~none:"" ~some:(fun defaults -> " Sample." ^ defaults) operation.defaults)
              in
              let main = "succeed \"\"" ^ String.concat "" (List.map called (Api.operations api)) in
              let source = "module Main exposing (main)\n\nimport Agent exposing (..)\nimport Sample\n\n\nmain =\n    " ^ main ^ "\n" in
              List.compare_lengths (Api.operations api) tools = 0
              &&
              match Lang.compile (Os.table (Os.granted ~apis:[ api ] "/w" ~net:[])) source with
              | Ok _ -> true
              | Error report -> Test.fail_reportf "%s\n%s\n%s" report source (Api.source api)));
      Test.make ~name:"a derived schema types a tool's arguments, and a program's call sends exactly the JSON the derived reader takes" ~count
        ~print:(fun asked -> Yojson.Basic.to_string (asked_to_json asked))
        Gen.(
          map2
            (fun (place, many) (maybe, note) -> { place; many; maybe; note })
            (pair places (list_size (int_range 0 3) places))
            (pair (option places) (option Pbt.key)))
        (fun asked ->
          let tool : Integration.Client.tool = { name = "ask"; about = ""; access = Changes; schema = Yojson.Safe.from_string (Yojson.Basic.to_string asked_jsonschema); answer = None } in
          let api = match Integration.Bridge.api ~module_name:"Bars" ~integration:"bars" [ tool ] with Ok api -> api | Error report -> Test.fail_report report in
          let made module_name name arguments = Value.V_constr { constructor = { module_name; name }; arguments } in
          let edged = function Left -> made "Bars" "Left" [] | Right at -> made "Bars" "Right" [ V_number (Float.of_int at) ] in
          let placed = function
            | Quiet -> made "Bars" "Quiet" []
            | Cover { seconds } -> made "Bars" "Cover" [ V_record [ ("seconds", V_number (Float.of_int seconds)) ] ]
            | Aside (name, edges) -> made "Bars" "Aside" [ V_string name; V_list (List.map edged edges) ]
          in
          let maybe shown = Option.fold ~none:(made "Maybe" "Nothing" []) ~some:(fun value -> made "Maybe" "Just" [ shown value ]) in
          let argument =
            Value.V_record
              [
                ("options", V_record [ ("maybe", maybe placed asked.maybe); ("note", maybe (fun note -> Value.V_string note) asked.note) ]);
                ("required", V_record [ ("many", V_list (List.map placed asked.many)); ("place", placed asked.place) ]);
              ]
          in
          let sent = Integration.Bridge.arguments api (Option.get (Api.operation api "ask")) argument in
          Derived.read asked_of_json sent = Ok asked || Test.fail_reportf "sent %s for a module of\n%s" (Yojson.Safe.to_string sent) (Api.source api));
    ]
