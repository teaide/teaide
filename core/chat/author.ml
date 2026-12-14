open Jsonkit.Primitives

type t =
  | Person of { key : string; name : string; colour : string } [@name "person"]
  | Assistant of { model : string } [@name "assistant"]
[@@deriving json, jsonschema] [@@compact_variants]

let trimmed limit text =
  let text = String.trim text in
  if String.length text <= limit then text else String.sub text 0 limit

let person ~key ~name ~colour = Person { key = trimmed 200 key; name = trimmed 200 name; colour = trimmed 40 colour }
let assistant ~model = Assistant { model = trimmed 200 model }
let key = function Person { key; _ } -> key | Assistant { model } -> "assistant:" ^ model

let of_json json =
  let said text = match Derived.Words.of_string text with Some words -> (words :> string) | None -> Jsonkit.of_json_error ~json "expected an author's words" in
  match of_json json with
  | Person { key; name; colour } -> person ~key:(said key) ~name:(said name) ~colour:(said colour)
  | Assistant { model } -> assistant ~model:(said model)
