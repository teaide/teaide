type t = { integration : string; api : Api.t; token : Config.token option; workspace : Tools.t }

type error =
  | Unreadable of string
  | Not_fetched of { url : string; status : int }
  | Unsupported of string
  | Rejected of string

let json_of_error error =
  let tagged tag fields = `Assoc (("error", `String tag) :: fields) in
  match error with
  | Unreadable path -> tagged "unreadable" [ ("path", `String path) ]
  | Not_fetched { url; status } -> tagged "not_fetched" [ ("url", `String url); ("status", `Int status) ]
  | Unsupported version -> tagged "unsupported" [ ("version", `String version) ]
  | Rejected reason -> tagged "rejected" [ ("reason", `String reason) ]

let load ~integration ~name ~spec ~base ~token =
  let member key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let converted swagger =
    let rec pointed = function
      | `Assoc fields ->
          `Assoc
            (List.map
               (fun (key, value) ->
                 match (key, value) with
                 | "$ref", `String pointer ->
                     ( key,
                       `String
                         (List.fold_left
                            (fun pointer (old, fresh) ->
                              if String.starts_with ~prefix:old pointer then
                                fresh ^ String.sub pointer (String.length old) (String.length pointer - String.length old)
                              else pointer)
                            pointer
                            [
                              ("#/definitions/", "#/components/schemas/");
                              ("#/parameters/", "#/components/parameters/");
                              ("#/responses/", "#/components/responses/");
                            ]) )
                 | _ -> (key, pointed value))
               fields)
      | `List items -> `List (List.map pointed items)
      | other -> other
    in
    let swagger = pointed swagger in
    let text key json = match member key json with `String text -> Some text | _ -> None in
    let fields = function `Assoc fields -> fields | _ -> [] in
    let entries key json = fields (member key json) in
    let listed key json = match member key json with `List items -> items | _ -> [] in
    let json_content schema = `Assoc [ ("application/json", `Assoc [ ("schema", schema) ]) ] in
    let parameter json =
      match (member "$ref" json, text "in" json) with
      | `String _, _ -> Some json
      | _, Some "body" -> None
      | _, _ ->
          Some
            (`Assoc
               (List.filter (fun (key, _) -> List.mem key [ "name"; "in"; "required"; "description" ]) (fields json)
               @ [
                   ( "schema",
                     `Assoc
                       (List.filter
                          (fun (key, _) -> List.mem key [ "type"; "items"; "enum"; "format"; "default"; "minimum"; "maximum" ])
                          (fields json)) );
                 ]))
    in
    let response json =
      match member "schema" json with
      | `Null -> json
      | schema ->
          `Assoc
            [
              ("description", Option.fold ~none:(`String "") ~some:(fun about -> `String about) (text "description" json));
              ("content", json_content schema);
            ]
    in
    let operation json =
      let body = List.find_opt (fun parameter -> text "in" parameter = Some "body") (listed "parameters" json) in
      `Assoc
        (List.filter_map
           (fun (key, value) ->
             match key with
             | "parameters" -> Some (key, `List (List.filter_map parameter (listed "parameters" json)))
             | "responses" -> Some (key, `Assoc (List.map (fun (code, answer) -> (code, response answer)) (entries "responses" json)))
             | "consumes" | "produces" | "schemes" -> None
             | _ -> Some (key, value))
           (fields json)
        @ Option.fold ~none:[]
            ~some:(fun body ->
              [
                ( "requestBody",
                  `Assoc [ ("required", member "required" body); ("content", json_content (member "schema" body)) ] );
              ])
            body)
    in
    let host = text "host" swagger in
    `Assoc
      [
        ("openapi", `String "3.0.0");
        ("info", member "info" swagger);
        ( "servers",
          `List
            (Option.fold ~none:[]
               ~some:(fun host ->
                 [
                   `Assoc
                     [
                       ( "url",
                         `String
                           ((match listed "schemes" swagger with `String scheme :: _ -> scheme | _ -> "https")
                           ^ "://" ^ host
                           ^ Option.value ~default:"" (text "basePath" swagger)) );
                     ];
                 ])
               host) );
        ( "paths",
          `Assoc
            (List.map
               (fun (path, item) ->
                 ( path,
                   `Assoc
                     (List.map
                        (fun (key, value) ->
                          match key with
                          | "parameters" -> (key, `List (List.filter_map parameter (listed "parameters" item)))
                          | "get" | "put" | "post" | "delete" | "options" | "head" | "patch" -> (key, operation value)
                          | _ -> (key, value))
                        (fields item)) ))
               (entries "paths" swagger)) );
        ( "components",
          `Assoc
            [
              ("schemas", member "definitions" swagger);
              ("parameters", `Assoc (List.filter_map (fun (key, json) -> Option.map (fun converted -> (key, converted)) (parameter json)) (entries "parameters" swagger)));
              ("responses", `Assoc (List.map (fun (key, json) -> (key, response json)) (entries "responses" swagger)));
              ( "securitySchemes",
                `Assoc
                  (List.map
                     (fun (key, scheme) ->
                       ( key,
                         match text "type" scheme with
                         | Some "basic" -> `Assoc [ ("type", `String "http"); ("scheme", `String "basic") ]
                         | Some _ | None -> scheme ))
                     (entries "securityDefinitions" swagger)) );
            ] );
      ]
  in
  let acyclic document =
    let prefix = "#/components/schemas/" in
    let target = function
      | `String pointer when String.starts_with ~prefix pointer ->
          Some (String.sub pointer (String.length prefix) (String.length pointer - String.length prefix))
      | _ -> None
    in
    let schemas = match member "schemas" (member "components" document) with `Assoc schemas -> schemas | _ -> [] in
    let rec targets json acc =
      match json with
      | `Assoc fields ->
          List.fold_left
            (fun acc (key, value) -> match (key, target value) with "$ref", Some name -> name :: acc | _ -> targets value acc)
            acc fields
      | `List items -> List.fold_left (fun acc item -> targets item acc) acc items
      | _ -> acc
    in
    let edges = Hashtbl.create 64
    and index = Hashtbl.create 64
    and low = Hashtbl.create 64
    and on = Hashtbl.create 64
    and component = Hashtbl.create 64
    and stack = ref []
    and counter = ref 0 in
    List.iter (fun (name, schema) -> Hashtbl.replace edges name (targets schema [])) schemas;
    let rec visit name =
      Hashtbl.replace index name !counter;
      Hashtbl.replace low name !counter;
      incr counter;
      stack := name :: !stack;
      Hashtbl.replace on name ();
      List.iter
        (fun next ->
          match (Hashtbl.mem edges next, Hashtbl.find_opt index next, Hashtbl.mem on next) with
          | true, None, _ ->
              visit next;
              Hashtbl.replace low name (min (Hashtbl.find low name) (Hashtbl.find low next))
          | true, Some seen, true -> Hashtbl.replace low name (min (Hashtbl.find low name) seen)
          | false, _, _ | true, Some _, false -> ())
        (Hashtbl.find edges name);
      if Hashtbl.find low name = Hashtbl.find index name then begin
        let rec pop () =
          match !stack with
          | top :: rest ->
              stack := rest;
              Hashtbl.remove on top;
              Hashtbl.replace component top name;
              if top <> name then pop ()
          | [] -> ()
        in
        pop ()
      end
    in
    List.iter (fun (name, _) -> if not (Hashtbl.mem index name) then visit name) schemas;
    let rec cut home json =
      match json with
      | `Assoc fields ->
          `Assoc
            (List.filter_map
               (fun (key, value) ->
                 match (key, target value) with
                 | "$ref", Some name when Hashtbl.find_opt component name = Hashtbl.find_opt component home -> None
                 | _ -> Some (key, cut home value))
               fields)
      | `List items -> `List (List.map (cut home) items)
      | other -> other
    in
    let replaced key value = function
      | `Assoc fields -> `Assoc ((key, value) :: List.remove_assoc key fields)
      | other -> other
    in
    replaced "components"
      (replaced "schemas" (`Assoc (List.map (fun (name, schema) -> (name, cut name schema)) schemas)) (member "components" document))
      document
  in
  let open Lwt_result.Syntax in
  let* text =
    if String.starts_with ~prefix:"https://" spec || String.starts_with ~prefix:"http://" spec then
      Lwt.map
        (Fun.flip Result.bind (fun (response : Http.response) ->
             match response.status with
             | 200 -> Ok response.body
             | status -> Error (`Openapi (Not_fetched { url = spec; status }))))
        (Http.request ~headers:[ "Accept: application/json, application/yaml, text/yaml, */*" ] Api.Get spec)
    else
      Lwt.return
        (match In_channel.with_open_bin spec In_channel.input_all with
        | text -> Ok text
        | exception Sys_error _ -> Error (`Openapi (Unreadable spec)))
  in
  let* document =
    Lwt.return (match Yojson.Safe.from_string text with json -> Ok json | exception Yojson.Json_error _ -> Yaml.parse text)
  in
  let* document =
    Lwt.return
      (match (member "openapi" document, member "swagger" document) with
      | `String version, _ when String.starts_with ~prefix:"3." version -> Ok document
      | `Float version, _ when Float.to_int version = 3 -> Ok document
      | _, `String "2.0" -> Ok (converted document)
      | (`String version, _ | _, `String version) -> Error (`Openapi (Unsupported version))
      | _ -> Error (`Openapi (Unsupported "")))
  in
  Lwt.return
    (Result.map
       (fun api ->
         {
           integration;
           api;
           token;
           workspace =
             Tools.limited
               { mounts = []; reads = Tools.Within []; net = []; seconds = 60; apis = [ api ] }
               (Tools.at (Sys.getcwd ()));
         })
       (Result.map_error
          (fun reason -> `Openapi (Rejected reason))
          (Api.parsed ~name ~base
             ~token:(Option.map (fun (token : Config.token) -> token.variable) token)
             ~only:[] (acyclic document))))

let api t = t.api
let device t = Device.Api t.api

let owned t name =
  match String.split_on_char '.' name with
  | [ "api"; module_name; key ] when module_name = Api.name t.api -> Api.operation t.api key
  | _ -> None

let class_of t ~name =
  Option.map
    (fun (operation : Api.operation) ->
      match operation.meth with
      | Api.Get | Head -> Value.Pure
      | Post | Put | Patch | Delete ->
          Value.Irreversible
            { question = t.integration ^ ": " ^ operation.key; declined = Device.refused ~name "The person did not allow this call." })
    (owned t name)

let answer t ~name argument =
  Option.map
    (fun _ ->
      Option.fold
        ~none:(Device.perform t.workspace ~name argument)
        ~some:(fun ({ variable; value } : Config.token) ->
          let previous = Sys.getenv_opt variable in
          Unix.putenv variable value;
          Fun.protect
            ~finally:(fun () -> Unix.putenv variable (Option.value ~default:"" previous))
            (fun () -> Device.perform t.workspace ~name argument))
        t.token)
    (owned t name)
