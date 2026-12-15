open Jsonkit.Primitives
open Derived.Lenient

type fault = { code : int option; [@option] [@drop_default] message : string option [@option] [@drop_default] } [@@deriving json]

type t =
  | Request of { id : Derived.Foreign.t; method_ : string; params : Derived.Foreign.t option }
  | Notification of { method_ : string; params : Derived.Foreign.t option }
  | Answer of { id : Derived.Foreign.t; result : Derived.Foreign.t }
  | Refusal of { id : Derived.Foreign.t; fault : fault }

type framing = Versioned | Bare

(** A message as it is written: every field it may have. *)
module Line = struct
  type version = V2 [@name "2.0"] [@@deriving json] [@@compact_variants]

  type t = {
    jsonrpc : version option; [@option] [@drop_default]
    id : Derived.Foreign.t option; [@option] [@drop_default]
    method_ : string option; [@key "method"] [@option] [@drop_default]
    params : Derived.Foreign.t option; [@option] [@drop_default]
    result : Derived.Foreign.t option; [@option] [@drop_default]
    error : fault option; [@option] [@drop_default]
  }
  [@@deriving json]
end

let message (line : Line.t) =
  match (line.id, line.method_, line.error) with
  | Some id, Some method_, _ -> Some (Request { id; method_; params = line.params })
  | None, Some method_, _ -> Some (Notification { method_; params = line.params })
  | id, None, Some fault -> Some (Refusal { id = Option.value ~default:(Derived.Foreign.Foreign `Null) id; fault })
  | Some id, None, None -> Some (Answer { id; result = Option.value ~default:(Derived.Foreign.Foreign `Null) line.result })
  | None, None, None -> None

let read json = Option.bind (Result.to_option (Derived.Foreign.read Line.of_json json)) message
let parsed text = Option.bind (Result.to_option (Derived.parsed Line.of_json text)) message

let to_json framing message =
  let jsonrpc = match framing with Versioned -> Some Line.V2 | Bare -> None in
  let line = { Line.jsonrpc; id = None; method_ = None; params = None; result = None; error = None } in
  Line.to_json
    (match message with
    | Request { id; method_; params } -> { line with id = Some id; method_ = Some method_; params }
    | Notification { method_; params } -> { line with method_ = Some method_; params }
    | Answer { id; result } -> { line with id = Some id; result = Some result }
    | Refusal { id; fault } -> { line with id = Some id; error = Some fault })

let notification ?params method_ = Notification { method_; params = Option.map (fun params -> Derived.Foreign.Foreign params) params }
let request ~id ?params method_ = Request { id = Foreign (`Int id); method_; params = Option.map (fun params -> Derived.Foreign.Foreign params) params }
let answer ~id result = Answer { id; result = Foreign result }
let refusal ~id ~code message = Refusal { id; fault = { code = Some code; message = Some message } }
