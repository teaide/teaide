open Jsonkit.Primitives

type event = { type_ : string option [@option] [@key "type"] } [@@deriving of_json]
type piece = { type_ : string option; [@option] [@key "type"] thinking : string option; [@option] text : string option [@option] } [@@deriving of_json]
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
    | { type_ = Some "content_block_delta" } -> carried block_delta_of_json (function
          | { delta = { type_ = Some "thinking_delta"; thinking = Some piece; _ } } -> [ Thinking piece ]
          | { delta = { type_ = Some "text_delta"; text = Some piece; _ } } -> [ Text piece ]
          | _ -> other)
    | { type_ = Some "content_block_start" } ->
        carried block_start_of_json (function
          | { content_block = { type_ = Some "thinking"; thinking = Some piece; _ } } when piece <> "" -> [ Thinking piece ]
          | { content_block = { type_ = Some "text"; text = Some piece; _ } } when piece <> "" -> [ Text piece ]
          | _ -> other)
    | { type_ = Some "message_start" } -> carried message_start_of_json (fun { message = { usage } } -> [ Usage (Event.usage usage) ])
    | { type_ = Some "message_delta" } ->
        carried message_delta_of_json (fun { delta = { stop_reason; stop_details }; usage } ->
            let stopped = function
              | "refusal" -> Event.Refused (Option.value ~default:"" (Option.bind stop_details (fun details -> details.category)))
              | reason -> Stopped reason
            in
            Option.to_list (Option.map (fun counts -> Event.Usage (Event.usage counts)) usage) @ Option.to_list (Option.map stopped stop_reason))
    | { type_ = Some "error" } ->
        carried failed_of_json (fun { error } -> [ Failed { code = Option.value ~default:"error" error.type_; message = Option.value ~default:"" error.message } ])
    | { type_ = Some _ | None } -> other)

let parsed line =
  let json body = Result.fold ~ok:events_of ~error:(fun _ -> [ Event.Unreadable line ]) (Derived.parsed Derived.Foreign.of_json body) in
  match String.starts_with ~prefix:"data:" line with
  | true -> json (String.trim (String.sub line 5 (String.length line - 5)))
  | false -> ( match String.starts_with ~prefix:"{" (String.trim line) with true -> json line | false -> [])
