open Jsonkit.Primitives

(** What a tool takes, as MCP describes it with JSON Schema. *)
type field = {
  key : string;
  kind : [ `String | `Integer | `Boolean | `Strings | `Object | `Choice of string list | `Objects ];
  about : string;
  need : [ `Required | `Optional ];
}

(** One tool a server offers: its schema and what it does with arguments. *)
type t = { name : string; about : string; access : Tool.access; fields : field list; run : Yojson.Safe.t -> (Yojson.Safe.t, Tool.failure) result }

let required key kind about = { key; kind; about; need = `Required }
let optional key kind about = { key; kind; about; need = `Optional }
let field arguments key =
  Option.bind
    (Result.to_option (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) arguments))
    (fun (Derived.Keyed.Keyed fields) -> Option.map Derived.Foreign.given (List.assoc_opt key fields))

let text arguments key = Option.bind (field arguments key) (function `String text -> Some text | _ -> None)
let number arguments key ~default = Option.fold ~none:default ~some:(function `Int number -> number | _ -> default) (field arguments key)

let string_list arguments key =
  Option.bind (field arguments key) (fun json ->
      Result.to_option (Derived.read (Derived.Lenient.list_of_json string_of_json) json))

let given arguments key =
  Option.to_result ~none:{ Tool.code = "missing_argument"; id = Tool.Named key; text = "Missing argument " ^ key } (text arguments key)

let flag arguments key ~set ~unset =
  match field arguments key with Some (`Bool true | `String "true") -> set | _ -> unset

let argument arguments key = Result.map_error (fun failure -> `Tool failure) (given arguments key)

let given_number arguments key =
  Option.to_result
    ~none:{ Tool.code = "missing_argument"; id = Tool.Named key; text = "Missing numeric argument " ^ key }
    (match field arguments key with Some (`Int n) -> Some n | Some (`String s) -> int_of_string_opt s | _ -> None)

type shape = { kind : string [@key "type"] } [@@deriving to_json]

type property = {
  kind : string; [@key "type"]
  items : shape option; [@option] [@drop_default]
  choices : string list option; [@key "enum"] [@option] [@drop_default]
  description : string;
}
[@@deriving to_json]

type schema = { kind : string [@key "type"]; properties : property Derived.Keyed.t; required : string list } [@@deriving to_json]

let tool ?answer (tool : t) : Tool.t =
  let described (field : field) =
    let kind, items, choices =
      match field.kind with
      | `String -> ("string", None, None)
      | `Integer -> ("integer", None, None)
      | `Boolean -> ("boolean", None, None)
      | `Strings -> ("array", Some { kind = "string" }, None)
      | `Object -> ("object", None, None)
      | `Objects -> ("array", Some { kind = "object" }, None)
      | `Choice names -> ("string", None, Some names)
    in
    (field.key, { kind; items; choices; description = field.about })
  in
  {
    name = tool.name;
    about = tool.about;
    access = tool.access;
    schema =
      schema_to_json
        {
          kind = "object";
          properties = Derived.Keyed.Keyed (List.rev_map described tool.fields);
          required = List.filter_map (fun field -> match field.need with `Required -> Some field.key | `Optional -> None) tool.fields;
        };
    answer;
    run = (fun given -> Result.map Yojson.Safe.to_basic (tool.run given));
  }
