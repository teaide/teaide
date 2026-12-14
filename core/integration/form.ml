type kind = Text | Number | Toggle | Choice of string list | Strings | Json
type need = Required | Optional
type t = { name : string; kind : kind; need : need; default : Yojson.Safe.t option; about : string }

let of_schema schema =
  let member key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text = function `String text -> Some text | _ -> None in
  let needed = match member "required" schema with `List names -> List.filter_map text names | _ -> [] in
  List.map
    (fun (name, property) ->
      let property = Schema.bare property in
      let words =
        match member "anyOf" property with
        | `List (_ :: _ as options) ->
            let found = List.filter_map (fun option -> text (member "const" option)) options in
            (match List.compare_lengths found options with 0 -> Some found | _ -> None)
        | _ -> None
      in
      {
        name;
        kind =
          (match (text (member "type" property), member "enum" property, words) with
          | _, _, Some words -> Choice words
          | _, `List options, None -> Choice (List.map (function `String text -> text | other -> Yojson.Safe.to_string other) options)
          | Some "string", _, None -> Text
          | Some ("integer" | "number"), _, None -> Number
          | Some "boolean", _, None -> Toggle
          | Some "array", _, None when text (member "type" (member "items" property)) = Some "string" -> Strings
          | _ -> Json);
        need = (if List.mem name needed then Required else Optional);
        default = (match member "default" property with `Null -> None | found -> Some found);
        about = Option.value ~default:"" (text (member "description" property));
      })
    (match member "properties" schema with `Assoc properties -> properties | _ -> [])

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
