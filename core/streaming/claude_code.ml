open Jsonkit.Primitives

type line = { type_ : string option [@option] [@key "type"] } [@@deriving of_json]
type stream_event = { event : Derived.Foreign.t } [@@deriving of_json]

type block = {
  type_ : string option; [@option] [@key "type"]
  name : string option; [@option]
  input : Derived.Foreign.t; [@default Derived.Foreign.Foreign `Null]
}
[@@deriving of_json]

type message = { content : block list option [@option] } [@@deriving of_json]
type assistant = { message : message } [@@deriving of_json]

type result = {
  is_error : bool option; [@option]
  subtype : string option; [@option]
  result : string option; [@option]
  usage : Event.counts option; [@option]
}
[@@deriving of_json]

let flags = [ "--output-format"; "stream-json"; "--include-partial-messages"; "--verbose" ]

let events_of line =
  let other = [ Event.Other line ] in
  let carried of_json events = Result.fold ~ok:events ~error:(fun _ -> other) (Derived.Foreign.read of_json line) in
  carried line_of_json (function
    | { type_ = Some "stream_event" } -> carried stream_event_of_json (fun { event } -> Messages.events_of event)
    | { type_ = Some "assistant" } ->
        carried assistant_of_json (fun { message = { content } } ->
            match
              List.filter_map
                (function
                  | { type_ = Some "tool_use"; name; input } -> Some (Event.Tool { name = Option.value ~default:"" name; input })
                  | { type_ = Some _ | None; _ } -> None)
                (Option.value ~default:[] content)
            with
            | [] -> other
            | tools -> tools)
    | { type_ = Some "result" } ->
        carried result_of_json (fun { is_error; subtype; result; usage } ->
            match (is_error, usage) with
            | Some true, _ -> [ Event.Failed { code = Option.value ~default:"error" subtype; message = Option.value ~default:"" result } ]
            | _, None -> other
            | _, Some counts -> [ Result { text = Option.value ~default:"" result; usage = Event.usage counts } ])
    | { type_ = Some _ | None } -> other)

let parsed line =
  match String.trim line with
  | "" -> []
  | trimmed -> Result.fold ~ok:events_of ~error:(fun _ -> [ Event.Unreadable line ]) (Derived.parsed Derived.Foreign.of_json trimmed)
