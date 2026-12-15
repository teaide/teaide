open Jsonkit.Primitives

type t =
  | Thinking of string
  | Text of string
  | Message of string
  | Tool of { name : string; input : Derived.Foreign.t }
  | Usage of Llm.usage
  | Stopped of string
  | Refused of string
  | Result of { text : string; usage : Llm.usage }
  | Failed of { code : string; message : string }
  | Other of Derived.Foreign.t
  | Unreadable of string

type counts = {
  input_tokens : int option; [@option]
  output_tokens : int option; [@option]
  cache_read_input_tokens : int option; [@option]
  cache_creation_input_tokens : int option; [@option]
}
[@@deriving of_json]

type fault = { type_ : string option; [@option] [@key "type"] message : string option [@option] } [@@deriving of_json]

let usage counts =
  let count = Option.value ~default:0 in
  {
    Llm.input = count counts.input_tokens;
    output = count counts.output_tokens;
    cached = count counts.cache_read_input_tokens;
    written = count counts.cache_creation_input_tokens;
  }
