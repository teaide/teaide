open Jsonkit.Primitives

(** The events of the Messages API stream TeaIDE reads; any other reads as an event it passes on. *)
type kind =
  | Content_block_delta [@name "content_block_delta"]
  | Content_block_start [@name "content_block_start"]
  | Message_start [@name "message_start"]
  | Message_delta [@name "message_delta"]
  | Error_event [@name "error"]
[@@deriving of_json] [@@compact_variants]

(** A piece of content: a delta of thinking or of text, a block that starts with some, or a tool call that begins. *)
type part = Thinking_delta [@name "thinking_delta"] | Text_delta [@name "text_delta"] | Thinking [@name "thinking"] | Text [@name "text"] | Tool_use [@name "tool_use"]
[@@deriving of_json] [@@compact_variants]

type event = { type_ : kind [@key "type"] } [@@deriving of_json]
type piece = { type_ : part; [@key "type"] thinking : string option; [@option] text : string option; [@option] name : string option [@option] } [@@deriving of_json]
type block_delta = { delta : piece } [@@deriving of_json]
type block_start = { content_block : piece } [@@deriving of_json]
type message = { usage : Event.counts } [@@deriving of_json]
type message_start = { message : message } [@@deriving of_json]
type stop_details = { category : string option [@option] } [@@deriving of_json]
type stop = { stop_reason : string option; [@option] stop_details : stop_details option [@option] } [@@deriving of_json]
type message_delta = { delta : stop; usage : Event.counts option [@option] } [@@deriving of_json]
type failed = { error : Event.fault } [@@deriving of_json]

let events_of event =
  let other = [ Event.Other event ] in
  let carried of_json events = Result.fold ~ok:events ~error:(fun _ -> other) (Derived.Foreign.read of_json event) in
  carried event_of_json (function
    | { type_ = Content_block_delta } -> carried block_delta_of_json (function
          | { delta = { type_ = Thinking_delta; thinking = Some piece; _ } } -> [ Event.Thinking piece ]
          | { delta = { type_ = Text_delta; text = Some piece; _ } } -> [ Event.Text piece ]
          | _ -> other)
    | { type_ = Content_block_start } ->
        carried block_start_of_json (function
          | { content_block = { type_ = Thinking; thinking = Some piece; _ } } when piece <> "" -> [ Event.Thinking piece ]
          | { content_block = { type_ = Text; text = Some piece; _ } } when piece <> "" -> [ Event.Text piece ]
          | { content_block = { type_ = Tool_use; name = Some name; _ } } -> [ Event.Composing name ]
          | _ -> other)
    | { type_ = Message_start } -> carried message_start_of_json (fun { message = { usage } } -> [ Usage (Event.usage usage) ])
    | { type_ = Message_delta } ->
        carried message_delta_of_json (fun { delta = { stop_reason; stop_details }; usage } ->
            let stopped = function
              | "refusal" -> Event.Refused (Option.value ~default:"" (Option.bind stop_details (fun details -> details.category)))
              | reason -> Stopped reason
            in
            Option.to_list (Option.map (fun counts -> Event.Usage (Event.usage counts)) usage) @ Option.to_list (Option.map stopped stop_reason))
    | { type_ = Error_event } ->
        carried failed_of_json (fun { error } ->
            [ Failed (Option.fold ~none:(Failure.Unknown (Derived.Words.spoken error.message)) ~some:(fun Event.Overloaded_error -> Failure.Overloaded) error.type_) ]))

let parsed line =
  let json body = Result.fold ~ok:events_of ~error:(fun _ -> [ Event.Unreadable line ]) (Derived.parsed Derived.Foreign.of_json body) in
  match String.starts_with ~prefix:"data:" line with
  | true -> json (String.trim (String.sub line 5 (String.length line - 5)))
  | false -> ( match String.starts_with ~prefix:"{" (String.trim line) with true -> json line | false -> [])
