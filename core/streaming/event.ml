type t =
  | Thinking of string
  | Text of string
  | Message of string
  | Tool of { name : string; input : Yojson.Safe.t }
  | Usage of Llm.usage
  | Stopped of string
  | Refused of string
  | Result of { text : string; usage : Llm.usage }
  | Failed of { code : string; message : string }
  | Other of Yojson.Safe.t
  | Unreadable of string

let usage_of_json json =
  let count key = Option.value ~default:0 (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key json)) in
  {
    Llm.input = count "input_tokens";
    output = count "output_tokens";
    cached = count "cache_read_input_tokens";
    written = count "cache_creation_input_tokens";
  }
