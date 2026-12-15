open Jsonkit.Primitives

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

(** A field as the summary of an integration writes it. *)
module Written = struct
  type kind = Text [@name "text"] | Number [@name "number"] | Toggle [@name "toggle"] | Choice [@name "choice"] | Strings [@name "strings"] | Json [@name "json"]
  [@@deriving to_json] [@@compact_variants]

  type need = Required [@name "required"] | Optional [@name "optional"] [@@deriving to_json] [@@compact_variants]

  type t = {
    name : string;
    kind : kind;
    need : need;
    about : string;
    options : string list option; [@option] [@drop_default]
    default : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving to_json]
end

let json field =
  (Written.to_json
     {
       name = field.name;
       kind = (match field.kind with Text -> Text | Number -> Number | Toggle -> Toggle | Choice _ -> Choice | Strings -> Strings | Json -> Json);
       need = (match field.need with Required -> Required | Optional -> Optional);
       about = field.about;
       options = (match field.kind with Choice options -> Some options | Text | Number | Toggle | Strings | Json -> None);
       default = Option.map Derived.Foreign.taken field.default;
     }
    :> Yojson.Safe.t)
