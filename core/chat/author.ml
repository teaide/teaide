type t = Person of { key : string; name : string; colour : string } | Assistant of { model : string }
type refusal = Not_object | Blank of string | Unknown_author of string

let trimmed limit text =
  let text = String.trim text in
  if String.length text <= limit then text else String.sub text 0 limit

let person ~key ~name ~colour = Person { key = trimmed 200 key; name = trimmed 200 name; colour = trimmed 40 colour }
let assistant ~model = Assistant { model = trimmed 200 model }
let key = function Person { key; _ } -> key | Assistant { model } -> "assistant:" ^ model

let to_json = function
  | Person { key; name; colour } ->
      `Assoc [ ("tag", `String "person"); ("key", `String key); ("name", `String name); ("colour", `String colour) ]
  | Assistant { model } -> `Assoc [ ("tag", `String "assistant"); ("model", `String model) ]

let of_json = function
  | `Assoc fields -> (
      let text name =
        match List.assoc_opt name fields with
        | Some (`String value) when String.trim value <> "" -> Ok value
        | Some _ | None -> Error (`Author (Blank name))
      in
      let ( let* ) = Result.bind in
      match List.assoc_opt "tag" fields with
      | Some (`String "person") ->
          let* key = text "key" in
          let* name = text "name" in
          let* colour = text "colour" in
          Ok (person ~key ~name ~colour)
      | Some (`String "assistant") -> Result.map (fun model -> assistant ~model) (text "model")
      | Some (`String other) -> Error (`Author (Unknown_author other))
      | Some _ | None -> Error (`Author (Blank "tag")))
  | _ -> Error (`Author Not_object)
