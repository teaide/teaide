open Jsonkit.Primitives

type kept = Ephemeral [@name "ephemeral"] [@@deriving to_json] [@@compact_variants]
type cache = { type_ : kept [@key "type"] } [@@deriving to_json]
type words = Text [@name "text"] [@@deriving to_json] [@@compact_variants]
type text = { type_ : words; [@key "type"] text : string; cache_control : cache option [@option] [@drop_default] } [@@deriving to_json]
type encoded = Base64 [@name "base64"] [@@deriving to_json] [@@compact_variants]
type source = { type_ : encoded; [@key "type"] media_type : string; data : string } [@@deriving to_json]
type picture = Image [@name "image"] [@@deriving to_json] [@@compact_variants]
type image = { type_ : picture; [@key "type"] source : source } [@@deriving to_json]
type t = Said of text | Shown of image
type content = Words of string | Blocks of t list
type role = User [@name "user"] | Assistant [@name "assistant"] [@@deriving to_json] [@@compact_variants]

let ephemeral = { type_ = Ephemeral }
let text ?cached text = Said { type_ = Text; text; cache_control = cached }
let image ~media data = Shown { type_ = Image; source = { type_ = Base64; media_type = media; data } }
let to_json = function Said text -> text_to_json text | Shown image -> image_to_json image
let content_to_json = function Words text -> string_to_json text | Blocks blocks -> list_to_json to_json blocks
let role : Llm.role -> role = function User -> User | Assistant -> Assistant

type message = { role : role; content : content } [@@deriving to_json]
