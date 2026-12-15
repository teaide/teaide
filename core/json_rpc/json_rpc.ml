open Jsonkit.Primitives
open Derived.Lenient

type version = V2 [@name "2.0"] [@@deriving json] [@@compact_variants]
type fault = { code : int option; [@option] message : string option [@option] } [@@deriving json]

type t = {
  jsonrpc : version option; [@option] [@drop_default]
  id : Derived.Foreign.t option; [@option] [@drop_default]
  method_ : string option; [@key "method"] [@option] [@drop_default]
  params : Derived.Foreign.t option; [@option] [@drop_default]
  result : Derived.Foreign.t option; [@option] [@drop_default]
  error : fault option; [@option] [@drop_default]
}
[@@deriving json]

let to_string message = Yojson.Basic.to_string (to_json message)
let empty = { jsonrpc = Some V2; id = None; method_ = None; params = None; result = None; error = None }

let notification ?params method_ =
  { empty with method_ = Some method_; params = Option.map (fun params -> Derived.Foreign.Foreign params) params }

let request ~id ?params method_ = { (notification ?params method_) with id = Some (Foreign (`Int id)) }
let answer ~id result = { empty with id = Some id; result = Some (Foreign result) }
let refusal ~id ~code message = { empty with id = Some id; error = Some { code = Some code; message = Some message } }
let unparsed report = refusal ~id:(Foreign `Null) ~code:(-32700) report
let number message = Option.bind message.id (function Derived.Foreign.Foreign (`Int id) -> Some id | Foreign _ -> None)
