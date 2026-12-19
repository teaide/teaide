open Jsonkit.Primitives

type t = { api : Api.t; token : Config.token option; workspace : Tools.t }

type error =
  | Unreadable of string [@name "unreadable"]
  | Not_fetched of { url : string; status : int } [@name "not_fetched"]
  | Unsupported of string [@name "unsupported"]
  | Rejected of string [@name "rejected"]
[@@deriving to_json] [@@compact_variants]

(** Which OpenAPI a document says it is, read for what fits. *)
module Stated = struct
  open Derived.Lenient

  (** A version, as a text or as a number. *)
  type version = Words of string | Number of float

  let version_of_json json = match json with `String words -> Words words | `Float number -> Number number | _ -> Jsonkit.of_json_error ~json "expected a version"

  type t = { openapi : version option; [@option] swagger : version option [@option] } [@@deriving of_json]
end

module Swagger = struct
  open Derived.Lenient

  type document = {
    host : string option; [@option]
    base_path : string option; [@key "basePath"] [@option]
    info : Derived.Foreign.t option; [@option]
    schemes : Derived.Foreign.t list option; [@option]
    paths : Derived.Foreign.t Derived.Keyed.t option; [@option]
    definitions : Derived.Foreign.t option; [@option]
    parameters : Derived.Foreign.t Derived.Keyed.t option; [@option]
    responses : Derived.Foreign.t Derived.Keyed.t option; [@option]
    security_definitions : Derived.Foreign.t Derived.Keyed.t option; [@key "securityDefinitions"] [@option]
  }
  [@@deriving of_json]

  type parameter = {
    pointer : string option; [@key "$ref"] [@option]
    position : string option; [@key "in"] [@option]
    required : Derived.Foreign.t option; [@option]
    schema : Derived.Foreign.t option; [@option]
  }
  [@@deriving of_json]

  type response = { description : string option; [@option] schema : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type scheme = { kind : string option [@key "type"] [@option] } [@@deriving of_json]
end

module Openapi = struct
  type media = { schema : Derived.Foreign.t } [@@deriving to_json]
  type content = { json : media [@key "application/json"] } [@@deriving to_json]
  type response = { description : string; content : content } [@@deriving to_json]
  type request = { required : Derived.Foreign.t; content : content } [@@deriving to_json]
  type server = { url : string } [@@deriving to_json]
  type security = { kind : string [@key "type"]; scheme : string } [@@deriving to_json]

  type components = {
    schemas : Derived.Foreign.t;
    parameters : Derived.Foreign.t Derived.Keyed.t;
    responses : Derived.Foreign.t Derived.Keyed.t;
    security_schemes : Derived.Foreign.t Derived.Keyed.t; [@key "securitySchemes"]
  }
  [@@deriving to_json]

  type document = {
    openapi : string;
    info : Derived.Foreign.t;
    servers : server list;
    paths : Derived.Foreign.t Derived.Keyed.t;
    components : components;
  }
  [@@deriving to_json]
end

let load ~name ~spec ~base ~token =
  let converted swagger =
    let foreign json = Derived.Foreign.of_json json in
    let null value = Option.value ~default:(foreign `Null) value in
    let dictionary value = Option.value ~default:(Derived.Keyed.Keyed []) value in
    let given value decode = Result.to_option (Derived.Foreign.read decode value) in
    let fields value =
      let Derived.Keyed.Keyed fields = dictionary (given value (Derived.Keyed.of_json Derived.Foreign.of_json)) in
      fields
    in
    let object_ fields = foreign (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed fields)) in
    let array values = foreign (list_to_json Derived.Foreign.to_json values) in
    let content value : Openapi.content = { json = { schema = value } } in
    let rec pointed value =
      match Derived.Foreign.given value with
      | `List items -> array (List.map (fun item -> pointed (Derived.Foreign.taken item)) items)
      | _ ->
          match given value (Derived.Keyed.of_json Derived.Foreign.of_json) with
          | None -> value
          | Some (Derived.Keyed.Keyed fields) ->
              object_
                (List.map
                   (fun (key, child) ->
                     let child =
                       match (key, Derived.Foreign.given child) with
                       | "$ref", `String pointer ->
                           foreign
                             (string_to_json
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
                                   ]))
                       | _ -> pointed child
                     in
                     (key, child))
                   fields)
    in
    let parameter value =
      match given value Swagger.parameter_of_json with
      | Some { pointer = Some _; _ } -> Some value
      | Some { position = Some "body"; _ } -> None
      | Some _ | None ->
          let fields = fields value in
          let retained names = List.filter (fun (key, _) -> List.mem key names) fields in
          let schema = object_ (retained [ "type"; "items"; "enum"; "format"; "default"; "minimum"; "maximum" ]) in
          Some (object_ (retained [ "name"; "in"; "required"; "description" ] @ [ ("schema", schema) ]))
    in
    let response value =
      match given value Swagger.response_of_json with
      | Some { schema = Some schema; description } ->
          foreign (Openapi.response_to_json { description = Option.value ~default:"" description; content = content schema })
      | Some _ | None -> value
    in
    let transformed_parameters value =
      match given value (list_of_json Derived.Foreign.of_json) with
      | Some items -> array (List.filter_map parameter items)
      | None -> array []
    in
    let operation value =
      let members = fields value in
      let body =
        Option.bind (List.find_map (function "parameters", value -> Some value | _ -> None) members) (fun value ->
            Option.bind (given value (list_of_json Derived.Foreign.of_json))
              (List.find_map (fun parameter ->
                   match given parameter Swagger.parameter_of_json with
                   | Some { position = Some "body"; required; schema; _ } ->
                       Some ("requestBody", foreign (Openapi.request_to_json { required = null required; content = content (null schema) }))
                   | Some _ | None -> None)))
      in
      object_
        (List.filter_map
           (fun (key, child) ->
             match key with
             | "parameters" -> Some (key, transformed_parameters child)
             | "responses" -> Some (key, object_ (List.map (fun (code, value) -> (code, response value)) (fields child)))
             | "consumes" | "produces" | "schemes" -> None
             | _ -> Some (key, child))
           members
        @ Option.to_list body)
    in
    let swagger = pointed (Derived.Foreign.taken swagger) in
    let fallback : Swagger.document =
      { host = None; base_path = None; info = None; schemes = None; paths = None; definitions = None;
        parameters = None; responses = None; security_definitions = None }
    in
    let spec = Option.value ~default:fallback (given swagger Swagger.document_of_json) in
    let (Derived.Keyed.Keyed paths) = dictionary spec.paths in
    let (Derived.Keyed.Keyed parameters) = dictionary spec.parameters in
    let (Derived.Keyed.Keyed responses) = dictionary spec.responses in
    let (Derived.Keyed.Keyed security) = dictionary spec.security_definitions in
    let servers =
      Option.to_list
        (Option.map
           (fun host : Openapi.server ->
             let scheme =
               match spec.schemes with
               | Some (first :: _) -> Option.value ~default:"https" (given first string_of_json)
               | Some [] | None -> "https"
             in
             { url = scheme ^ "://" ^ host ^ Option.value ~default:"" spec.base_path })
           spec.host)
    in
    let paths =
      List.map
        (fun (path, item) ->
          (path, object_
             (List.map
                (fun (key, child) ->
                  match key with
                  | "parameters" -> (key, transformed_parameters child)
                  | "get" | "put" | "post" | "delete" | "options" | "head" | "patch" -> (key, operation child)
                  | _ -> (key, child))
                (fields item))))
        paths
    in
    let security_schemes =
      List.map
        (fun (key, scheme) ->
          match given scheme Swagger.scheme_of_json with
          | Some { kind = Some "basic" } -> (key, foreign (Openapi.security_to_json { kind = "http"; scheme = "basic" }))
          | Some _ | None -> (key, scheme))
        security
    in
    (Openapi.document_to_json
       {
         openapi = "3.0.0";
         info = null spec.info;
         servers;
         paths = Keyed paths;
         components =
           {
             schemas = null spec.definitions;
             parameters = Keyed (List.filter_map (fun (key, value) -> Option.map (fun value -> (key, value)) (parameter value)) parameters);
             responses = Keyed (List.map (fun (key, value) -> (key, response value)) responses);
             security_schemes = Keyed security_schemes;
           };
       }
      :> Yojson.Safe.t)
  in
  let open Lwt_result.Syntax in
  let* text =
    if String.starts_with ~prefix:"https://" spec || String.starts_with ~prefix:"http://" spec then
      Lwt.map
        (Fun.flip Result.bind (fun (response : Http.response) ->
             match response.status with
             | Named Success -> Ok response.body
             | status -> Error (`Openapi (Not_fetched { url = spec; status = Status.code status }))))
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
      (match Result.map (fun (stated : Stated.t) -> (stated.openapi, stated.swagger)) (Derived.read Stated.of_json document) with
      | Ok (Some (Words version), _) when String.starts_with ~prefix:"3." version -> Ok document
      | Ok (Some (Number version), _) when Float.to_int version = 3 -> Ok document
      | Ok (_, Some (Words "2.0")) -> Ok (converted document)
      | Ok ((Some (Words version), _ | _, Some (Words version))) -> Error (`Openapi (Unsupported version))
      | Ok _ | Error _ -> Error (`Openapi (Unsupported "")))
  in
  Lwt.return
    (Result.map
       (fun api ->
         {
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
             ~only:[] document)))

let api t = t.api
let device t = Device.Api t.api

let owned t name =
  match String.split_on_char '.' name with
  | [ "api"; module_name; key ] when module_name = Api.name t.api -> Api.operation t.api key
  | _ -> None

let answer t ~name argument =
  Option.map
    (fun _ ->
      match t.token with
      | None -> Device.perform t.workspace ~name argument
      | Some { variable; value } ->
          let previous = Sys.getenv_opt variable in
          Unix.putenv variable value;
          Fun.protect
            ~finally:(fun () -> Unix.putenv variable (Option.value ~default:"" previous))
            (fun () -> Device.perform t.workspace ~name argument))
    (owned t name)
