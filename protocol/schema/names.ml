let words text =
  String.split_on_char '.' text
  |> List.concat_map (String.split_on_char '_')
  |> List.filter (fun word -> word <> "")

let ocaml_constructor kind = String.capitalize_ascii (String.concat "_" (words kind))
let elm_constructor kind = String.concat "" (List.map String.capitalize_ascii (words kind))
let ocaml_id id = id ^ "_id"
let ocaml_id_constructor id = String.capitalize_ascii (ocaml_id id)
let elm_id id = elm_constructor id ^ "Id"

let elm_field name =
  match words name with
  | first :: rest -> String.concat "" (first :: List.map String.capitalize_ascii rest)
  | [] -> name
