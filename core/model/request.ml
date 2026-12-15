open Jsonkit.Primitives

(** What the Messages API is asked. *)
module Messages = struct
  type thought = Adaptive [@name "adaptive"] [@@deriving to_json] [@@compact_variants]
  type display = Summarized [@name "summarized"] [@@deriving to_json] [@@compact_variants]
  type thinking = { type_ : thought; [@key "type"] display : display } [@@deriving to_json]
  type effort = Low [@name "low"] | Medium [@name "medium"] | High [@name "high"] [@@deriving to_json] [@@compact_variants]
  type output = { effort : effort } [@@deriving to_json]
  type fallbacks = Default [@name "default"] [@@deriving to_json] [@@compact_variants]

  type t = {
    model : string;
    max_tokens : int;
    stream : bool;
    thinking : thinking;
    output_config : output;
    fallbacks : fallbacks option; [@option] [@drop_default]
    cache_control : Streaming.Block.cache;
    system : Streaming.Block.t list;
    messages : Streaming.Block.message list;
  }
  [@@deriving to_json]
end

(** What an OpenAI-compatible endpoint is asked. *)
module Completions = struct
  type words = Text [@name "text"] [@@deriving to_json] [@@compact_variants]
  type picture = Image_url [@name "image_url"] [@@deriving to_json] [@@compact_variants]
  type text = { type_ : words; [@key "type"] text : string } [@@deriving to_json]
  type link = { url : string } [@@deriving to_json]
  type image = { type_ : picture; [@key "type"] image_url : link } [@@deriving to_json]
  type part = Said of text | Shown of image
  type content = Words of string | Parts of part list

  let part_to_json = function Said text -> text_to_json text | Shown image -> image_to_json image
  let content_to_json = function Words text -> string_to_json text | Parts parts -> list_to_json part_to_json parts

  type role = System [@name "system"] | User [@name "user"] | Assistant [@name "assistant"] [@@deriving to_json] [@@compact_variants]
  type message = { role : role; content : content } [@@deriving to_json]
  type options = { include_usage : bool } [@@deriving to_json]
  type t = { model : string; max_tokens : int; stream : bool; stream_options : options; messages : message list } [@@deriving to_json]
end
