type kind = Text | Number | Toggle | Choice of string list | Strings | Json
type need = Required | Optional
type t = { name : string; kind : kind; need : need; default : Yojson.Safe.t option; about : string }

let of_schema schema =
  let open Yojson.Safe.Util in
  let needed = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "required" schema))) in
  List.map
    (fun (name, property) ->
      {
        name;
        kind =
          (match (to_string_option (member "type" property), member "enum" property) with
          | _, `List options -> Choice (List.map (function `String text -> text | other -> Yojson.Safe.to_string other) options)
          | Some "string", _ -> Text
          | Some ("integer" | "number"), _ -> Number
          | Some "boolean", _ -> Toggle
          | Some "array", _ when to_string_option (member "type" (member "items" property)) = Some "string" -> Strings
          | _ -> Json);
        need = (if List.mem name needed then Required else Optional);
        default = (match member "default" property with `Null -> None | found -> Some found);
        about = Option.value ~default:"" (to_string_option (member "description" property));
      })
    (Option.value ~default:[] (to_option to_assoc (member "properties" schema)))

let json field =
  `Assoc
    ([
       ("name", `String field.name);
       ( "kind",
         `String
           (match field.kind with
           | Text -> "text"
           | Number -> "number"
           | Toggle -> "toggle"
           | Choice _ -> "choice"
           | Strings -> "strings"
           | Json -> "json") );
       ("need", `String (match field.need with Required -> "required" | Optional -> "optional"));
       ("about", `String field.about);
     ]
    @ (match field.kind with
      | Choice options -> [ ("options", `List (List.map (fun option -> `String option) options)) ]
      | Text | Number | Toggle | Strings | Json -> [])
    @ Option.fold ~none:[] ~some:(fun value -> [ ("default", value) ]) field.default)
