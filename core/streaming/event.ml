open Jsonkit.Primitives
open Derived.Lenient

type running = { key : string; line : string; why : string option;  (** The agent's own words for it. *) runtime : int option }

type native_activity = Running_command of running | Calling_integration of string option | Searching_web

type own_step =
  | File_read of { path : string; lines : int option }
  | Command_ran of { key : string; line : string; why : string option; code : int; seconds : float; output : string }
  | Page_read of { url : string; output : string }
  | Web_searched of { query : string; results : int; output : string }

type t =
  | Thinking of string
  | Text of string
  | Message of { item : string option; text : string }
  | Composing of string
  | Tool of { name : string; input : Derived.Foreign.t }
  | Own_server of { server : string; tool : string; outcome : (string, string) result }
  | Own_tool of own_step
  | Files_touched
  | Native_activity of native_activity list
  | Command_said of { key : string; more : string }
  | Usage of Llm.usage
  | Stopped of string
  | Refused of string
  | Result of { text : string; usage : Llm.usage }
  | Failed of Failure.t
  | Other of Derived.Foreign.t
  | Unreadable of string

type counts = {
  input_tokens : int option; [@option]
  output_tokens : int option; [@option]
  cache_read_input_tokens : int option; [@option]
  cache_creation_input_tokens : int option; [@option]
}
[@@deriving of_json]

(** The kinds of the API's errors TeaIDE tells apart; any other reads as none. *)
type kind = Overloaded_error [@name "overloaded_error"] [@@deriving of_json] [@@compact_variants]

type fault = { type_ : kind option; [@option] [@key "type"] message : string option [@option] } [@@deriving of_json]

let usage counts =
  let count = Option.value ~default:0 in
  {
    Llm.input = count counts.input_tokens;
    output = count counts.output_tokens;
    cached = count counts.cache_read_input_tokens;
    written = count counts.cache_creation_input_tokens;
  }
