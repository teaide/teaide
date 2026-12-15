open Jsonkit.Primitives
open Derived.Lenient

(** An endpoint's error code: a word, or the number of an HTTP status. *)
module Code = struct
  type t = string

  let of_json json = match json with `String code -> code | `Int code -> string_of_int code | _ -> Jsonkit.of_json_error ~json "expected a code"
end

type fault = { code : Code.t option; [@option] type_ : string option; [@option] [@key "type"] message : string option [@option] } [@@deriving of_json]

(** What went wrong, as a record or in plain words. *)
module Error = struct
  type t = Fault of fault | Words of string

  let of_json = function `String words -> Words words | json -> Fault (fault_of_json json)
end

type delta = { reasoning_content : string option; [@option] reasoning : string option; [@option] content : string option [@option] } [@@deriving of_json]
type choice = { delta : delta option; [@option] finish_reason : string option [@option] } [@@deriving of_json]
type details = { cached_tokens : int option [@option] } [@@deriving of_json]

type usage = {
  prompt_tokens : int option; [@option]
  completion_tokens : int option; [@option]
  prompt_tokens_details : details option; [@option]
}
[@@deriving of_json]

type chunk = { error : Error.t option; [@option] choices : choice list option; [@option] usage : usage option [@option] } [@@deriving of_json]

let events_of json =
  let said text = Option.bind text (function "" -> None | text -> Some text) in
  let heard { error; choices; usage } =
    match error with
    | Some (Fault { code; type_; message }) ->
        [
          Event.Failed
            {
              code = Option.value ~default:"error" (Option.fold ~none:(said type_) ~some:Option.some code);
              message = Option.value ~default:"" message;
            };
        ]
    | Some (Words message) -> [ Failed { code = "error"; message } ]
    | None ->
        let choice = Option.bind choices (fun choices -> List.nth_opt choices 0) in
        let delta = Option.bind choice (fun choice -> choice.delta) in
        let piece field = Option.bind delta (fun delta -> said (field delta)) in
        let stopped = function
          | "length" -> Event.Stopped "max_tokens"
          | "content_filter" -> Refused "content_filter"
          | "stop" -> Stopped "end_turn"
          | reason -> Stopped reason
        in
        let spent { prompt_tokens; completion_tokens; prompt_tokens_details } =
          let count = Option.value ~default:0 in
          let cached = count (Option.bind prompt_tokens_details (fun details -> details.cached_tokens)) in
          Event.Usage { Llm.input = max 0 (count prompt_tokens - cached); cached; output = count completion_tokens; written = 0 }
        in
        List.filter_map Fun.id
          [
            Option.map
              (fun piece -> Event.Thinking piece)
              (Option.fold ~none:(piece (fun delta -> delta.reasoning)) ~some:Option.some (piece (fun delta -> delta.reasoning_content)));
            Option.map (fun piece -> Event.Text piece) (piece (fun delta -> delta.content));
            Option.map stopped (Option.bind choice (fun choice -> said choice.finish_reason));
            Option.map spent usage;
          ]
  in
  match Result.map heard (Derived.Foreign.read chunk_of_json json) with Ok (_ :: _ as events) -> events | Ok [] | Error _ -> [ Other json ]

let parsed line =
  let json body = Result.fold ~ok:events_of ~error:(fun _ -> [ Event.Unreadable line ]) (Derived.parsed Derived.Foreign.of_json body) in
  match String.starts_with ~prefix:"data:" line with
  | true -> ( match String.trim (String.sub line 5 (String.length line - 5)) with "[DONE]" -> [] | body -> json body)
  | false -> ( match String.starts_with ~prefix:"{" (String.trim line) with true -> json line | false -> [])
