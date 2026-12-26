open Jsonkit.Primitives

type line = { type_ : string option; [@option] [@key "type"] uuid : string option [@option] } [@@deriving of_json]
type stream_event = { event : Derived.Foreign.t } [@@deriving of_json]

(** The pieces of an assistant message TeaIDE reads; any other is passed by. *)
type block_kind = Text [@name "text"] | Tool_use [@name "tool_use"] [@@deriving of_json] [@@compact_variants]

type block = {
  type_ : block_kind; [@key "type"]
  name : string option; [@option]
  text : string option; [@option]
  input : Derived.Foreign.t; [@default Derived.Foreign.Foreign `Null]
}
[@@deriving of_json]

(** The name Claude Code gives a message it wrote itself, such as an error its [result] line repeats. *)
type author = Synthetic [@name "<synthetic>"] [@@deriving of_json] [@@compact_variants]

type message = { model : Derived.Foreign.t option; [@option] content : Derived.Foreign.t list option [@option] } [@@deriving of_json]
type assistant = { message : message } [@@deriving of_json]

type result = {
  is_error : bool option; [@option]
  result : string option; [@option]
  usage : Event.counts option; [@option]
}
[@@deriving of_json]

let flags = [ "--output-format"; "stream-json"; "--include-partial-messages"; "--verbose" ]

let events_of line =
  let other = [ Event.Other line ] in
  let carried of_json events = Result.fold ~ok:events ~error:(fun _ -> other) (Derived.Foreign.read of_json line) in
  carried line_of_json (function
    | { type_ = Some "stream_event"; _ } -> carried stream_event_of_json (fun { event } -> Messages.events_of event)
    | { type_ = Some "assistant"; uuid } ->
        carried assistant_of_json (fun { message = { model; content } } ->
            let written = Option.fold ~none:(Option.value ~default:[] content) ~some:(fun Synthetic -> []) (Option.bind model (fun model -> Result.to_option (Derived.Foreign.read author_of_json model))) in
            match
              List.filter_map
                (fun content ->
                  Option.bind (Result.to_option (Derived.Foreign.read block_of_json content)) (function
                    | { type_ = Text; text; _ } -> Option.map (fun text -> Event.Message { item = uuid; text }) text
                    | { type_ = Tool_use; name; input; _ } -> Some (Event.Tool { name = Option.value ~default:"" name; input })))
                written
            with
            | [] -> other
            | said -> said)
    | { type_ = Some "result"; _ } ->
        carried result_of_json (fun { is_error; result; usage } ->
            match (is_error, usage) with
            | Some true, _ -> [ Event.Failed (Failure.of_claude_code (Option.value ~default:"" result)) ]
            | _, None -> other
            | _, Some counts -> [ Result { text = Option.value ~default:"" result; usage = Event.usage counts } ])
    | { type_ = Some _ | None; _ } -> other)

let parsed line =
  match String.trim line with
  | "" -> []
  | trimmed -> Result.fold ~ok:events_of ~error:(fun _ -> [ Event.Unreadable line ]) (Derived.parsed Derived.Foreign.of_json trimmed)
