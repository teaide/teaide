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
let text arguments key = Yojson.Safe.Util.(to_string_option (member key arguments))
let number arguments key ~default = Option.value ~default (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key arguments))

let given arguments key =
  Option.to_result ~none:{ Tool.code = "missing_argument"; id = `String key; text = "Missing argument " ^ key } (text arguments key)

let flag arguments key ~set ~unset =
  match Yojson.Safe.Util.member key arguments with `Bool true | `String "true" -> set | _ -> unset

let argument arguments key = Result.map_error (fun failure -> `Tool failure) (given arguments key)

let given_number arguments key =
  Option.to_result
    ~none:{ Tool.code = "missing_argument"; id = `String key; text = "Missing numeric argument " ^ key }
    (match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None)

let tool ?answer (tool : t) : Tool.t =
  let described (field : field) =
    ( field.key,
      `Assoc
        ((match field.kind with
         | `String -> [ ("type", `String "string") ]
         | `Integer -> [ ("type", `String "integer") ]
         | `Boolean -> [ ("type", `String "boolean") ]
         | `Strings -> [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "string") ]) ]
         | `Object -> [ ("type", `String "object") ]
         | `Objects -> [ ("type", `String "array"); ("items", `Assoc [ ("type", `String "object") ]) ]
         | `Choice names -> [ ("type", `String "string"); ("enum", `List (List.map (fun name -> `String name) names)) ])
        @ [ ("description", `String field.about) ]) )
  in
  {
    name = tool.name;
    about = tool.about;
    access = tool.access;
    schema =
      `Assoc
        [
          ("type", `String "object");
          ("properties", `Assoc (List.rev_map described tool.fields));
          ("required", `List (List.filter_map (fun field -> match field.need with `Required -> Some (`String field.key) | `Optional -> None) tool.fields));
        ];
    answer = Option.map (fun answer -> Yojson.Safe.to_basic (Answer.json answer)) answer;
    run = (fun given -> Result.map Yojson.Safe.to_basic (tool.run given));
  }
