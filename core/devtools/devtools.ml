(** What TeaIDE asks the browser, by the Chrome DevTools Protocol, and the fields of its answers and events it reads. *)

open Jsonkit.Primitives
open Derived.Lenient

type screencast = {
  format : string;
  quality : int;
  max_width : int; [@key "maxWidth"]
  max_height : int; [@key "maxHeight"]
  every_nth_frame : int; [@key "everyNthFrame"]
}
[@@deriving to_json]

type acked = { session_id : int [@key "sessionId"] } [@@deriving to_json]

type evaluating = {
  expression : string;
  await_promise : bool option; [@key "awaitPromise"] [@option] [@drop_default]
  return_by_value : bool; [@key "returnByValue"]
}
[@@deriving to_json]

type creating = { url : string } [@@deriving to_json]
type attaching = { target_id : string; [@key "targetId"] flatten : bool } [@@deriving to_json]
type metrics = { width : int; height : int; device_scale_factor : int; [@key "deviceScaleFactor"] mobile : bool } [@@deriving to_json]
type navigating = { url : string } [@@deriving to_json]
type entering = { entry_id : int [@key "entryId"] } [@@deriving to_json]

type key = {
  type_ : string; [@key "type"]
  key : string option; [@option] [@drop_default]
  code : string option; [@option] [@drop_default]
  windows_virtual_key_code : int option; [@key "windowsVirtualKeyCode"] [@option] [@drop_default]
  text : string option; [@option] [@drop_default]
  commands : string list option; [@option] [@drop_default]
}
[@@deriving to_json]

type mouse = {
  type_ : string; [@key "type"]
  x : float;
  y : float;
  button : string option; [@option] [@drop_default]
  click_count : int option; [@key "clickCount"] [@option] [@drop_default]
  delta_x : float option; [@key "deltaX"] [@option] [@drop_default]
  delta_y : float option; [@key "deltaY"] [@option] [@drop_default]
}
[@@deriving to_json]

type inserting = { text : string } [@@deriving to_json]
type clip = { x : float; y : float; width : float; height : float; scale : float } [@@deriving to_json]

type shooting = {
  format : string;
  quality : int option; [@option] [@drop_default]
  clip : clip option; [@option] [@drop_default]
  capture_beyond_viewport : bool option; [@key "captureBeyondViewport"] [@option] [@drop_default]
}
[@@deriving to_json]

type clearing = { origin : string; storage_types : string [@key "storageTypes"] } [@@deriving to_json]
type node = { backend_node_id : int [@key "backendNodeId"] } [@@deriving to_json]
type closing = { target_id : string [@key "targetId"] } [@@deriving to_json]
type pattern = { url_pattern : string [@key "urlPattern"] } [@@deriving to_json]
type fetching = { patterns : pattern list } [@@deriving to_json]
type failing = { request_id : string; [@key "requestId"] error_reason : string [@key "errorReason"] } [@@deriving to_json]
type continuing = { request_id : string [@key "requestId"] } [@@deriving to_json]
type header = { name : string; value : string } [@@deriving to_json]

type fulfilling = {
  request_id : string; [@key "requestId"]
  response_code : int; [@key "responseCode"]
  response_headers : header list option; [@key "responseHeaders"] [@option] [@drop_default]
  body : string;
}
[@@deriving to_json]

(** A message of the browser: an answer to [id], or an event. *)
type message = {
  id : int option; [@option]
  method_ : string option; [@key "method"] [@option]
  error : Derived.Foreign.t option; [@option]
  result : Derived.Foreign.t option; [@option]
  session_id : string option; [@key "sessionId"] [@option]
  params : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

type said = { message : string option [@option] } [@@deriving of_json]

(** A message to the browser. *)
type asking = {
  id : int;
  method_ : string; [@key "method"]
  params : Derived.Foreign.t;
  session_id : string option; [@key "sessionId"] [@option] [@drop_default]
}
[@@deriving to_json]

type device = { device_width : float; [@key "deviceWidth"] [@default 0.] device_height : float [@key "deviceHeight"] [@default 0.] } [@@deriving of_json]

type frame = { data : string option; [@option] metadata : device option; [@option] session_id : int option [@key "sessionId"] [@option] } [@@deriving of_json]
type framed = { parent_id : string option; [@key "parentId"] [@option] url : string option [@option] } [@@deriving of_json]
type navigated = { frame : framed } [@@deriving of_json]
type remote = { value : Derived.Foreign.t option; [@option] description : string option [@option] } [@@deriving of_json]
type described = { description : string option [@option] } [@@deriving of_json]
type thrown = { text : string option; [@option] exception_ : described option [@key "exception"] [@option] } [@@deriving of_json]

type evaluated = {
  result : remote option; [@option]
  exception_details : thrown option; [@key "exceptionDetails"] [@option]
}
[@@deriving of_json]

type console = { type_ : string option; [@key "type"] [@option] args : remote list option [@option] } [@@deriving of_json]
type excepted = { exception_details : thrown option [@key "exceptionDetails"] [@option] } [@@deriving of_json]
type entry = { level : string option; [@option] text : string option [@option] } [@@deriving of_json]
type logged = { entry : entry } [@@deriving of_json]
type request = { method_ : string option; [@key "method"] [@option] url : string option [@option] } [@@deriving of_json]

(** A request the page makes, held until it is answered. *)
type paused = { request_id : string option; [@key "requestId"] [@option] request : request option [@option] } [@@deriving of_json]

type sent = { request_id : string option; [@key "requestId"] [@option] timestamp : float option; [@option] request : request option [@option] }
[@@deriving of_json]

type status = { status : float option [@option] } [@@deriving of_json]
type received = { request_id : string option; [@key "requestId"] [@option] response : status option [@option] } [@@deriving of_json]
type loaded = { request_id : string option; [@key "requestId"] [@option] timestamp : float option [@option] } [@@deriving of_json]
type created = { target_id : string [@key "targetId"] } [@@deriving of_json]
type attached = { session_id : string [@key "sessionId"] } [@@deriving of_json]
type gone = { error_text : string option [@key "errorText"] [@option] } [@@deriving of_json]
type step = { id : int } [@@deriving of_json]
type history = { current_index : int; [@key "currentIndex"] [@default 0] entries : step list option [@option] } [@@deriving of_json]
type shot = { data : string } [@@deriving of_json]
type cookie = { domain : string option [@option] } [@@deriving of_json]
type cookies = { cookies : cookie list option [@option] } [@@deriving of_json]
type valued = { value : Derived.Foreign.t option [@option] } [@@deriving of_json]

(** A node of the accessibility tree. *)
type ax = {
  node_id : string option; [@key "nodeId"] [@option]
  ignored : bool option; [@option]
  role : valued option; [@option]
  name : valued option; [@option]
  child_ids : string list option; [@key "childIds"] [@option]
  backend_dom_node_id : int option; [@key "backendDOMNodeId"] [@option]
}
[@@deriving of_json]

type tree = { nodes : ax list option [@option] } [@@deriving of_json]
type quad = { content : float list option [@option] } [@@deriving of_json]
type boxed = { model : quad option [@option] } [@@deriving of_json]
