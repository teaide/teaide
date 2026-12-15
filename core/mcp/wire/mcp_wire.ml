open Jsonkit.Primitives
open Derived.Lenient

module Info = struct
  type t = { name : string; version : string option [@option] [@drop_default] } [@@deriving json]
end

module Listing = struct
  type t = { subscribe : bool option; [@option] [@drop_default] list_changed : bool option [@key "listChanged"] [@option] [@drop_default] }
  [@@deriving json]
end

module Capabilities = struct
  type t = {
    tools : Listing.t option; [@option] [@drop_default]
    resources : Listing.t option; [@option] [@drop_default]
    prompts : Listing.t option; [@option] [@drop_default]
  }
  [@@deriving json]
end

module Initialize = struct
  type t = {
    protocol_version : string option; [@key "protocolVersion"] [@option] [@drop_default]
    capabilities : Capabilities.t option; [@option] [@drop_default]
    client_info : Info.t option; [@key "clientInfo"] [@option] [@drop_default]
  }
  [@@deriving json]
end

module Initialized = struct
  type t = {
    protocol_version : string option; [@key "protocolVersion"] [@option] [@drop_default]
    capabilities : Capabilities.t option; [@option] [@drop_default]
    server_info : Info.t option; [@key "serverInfo"] [@option] [@drop_default]
    instructions : string option; [@option] [@drop_default]
  }
  [@@deriving json]
end

module Tool = struct
  type annotations = { read_only_hint : bool option [@key "readOnlyHint"] [@option] [@drop_default] } [@@deriving json]

  type t = {
    name : string;
    description : string option; [@option] [@drop_default]
    input_schema : Derived.Foreign.t option; [@key "inputSchema"] [@option] [@drop_default]
    output_schema : Derived.Foreign.t option; [@key "outputSchema"] [@option] [@drop_default]
    annotations : annotations option; [@option] [@drop_default]
  }
  [@@deriving json]
end

module Page = struct
  type t = { cursor : string option [@option] [@drop_default] } [@@deriving json]
end

module Tools = struct
  type t = { tools : Tool.t list; next_cursor : string option [@key "nextCursor"] [@option] [@drop_default] } [@@deriving json]
end

module Call = struct
  type meta = { traceparent : string } [@@deriving json]

  type t = {
    name : string option; [@option] [@drop_default]
    arguments : Derived.Foreign.t option; [@option] [@drop_default]
    meta : meta option; [@key "_meta"] [@option] [@drop_default]
  }
  [@@deriving json]
end

module Part = struct
  type resource = {
    uri : string option; [@option] [@drop_default]
    mime_type : string option; [@key "mimeType"] [@option] [@drop_default]
    text : string option; [@option] [@drop_default]
  }
  [@@deriving json]

  type t = Text of string | Image of { mime_type : string; data : string } | Resource of resource

  (** A part as it is written: its kind, and the fields of each kind. *)
  module Line = struct
    type kind = Text [@name "text"] | Image [@name "image"] | Resource [@name "resource"] [@@deriving json] [@@compact_variants]

    type t = {
      type_ : kind; [@key "type"]
      text : string option; [@option] [@drop_default]
      data : string option; [@option] [@drop_default]
      mime_type : string option; [@key "mimeType"] [@option] [@drop_default]
      resource : resource option; [@option] [@drop_default]
    }
    [@@deriving json]
  end

  let of_json json =
    let line = Line.of_json json in
    let needs = Option.fold ~none:(fun () -> Jsonkit.of_json_error ~json "a part without what its kind carries") ~some:(fun part () -> part) in
    needs
      (match line.type_ with
      | Text -> Option.map (fun text -> Text text) line.text
      | Image -> Option.bind line.mime_type (fun mime_type -> Option.map (fun data -> Image { mime_type; data }) line.data)
      | Resource -> Option.map (fun resource -> Resource resource) line.resource)
      ()

  let to_json part =
    let line type_ = { Line.type_; text = None; data = None; mime_type = None; resource = None } in
    Line.to_json
      (match part with
      | Text text -> { (line Text) with text = Some text }
      | Image { mime_type; data } -> { (line Image) with data = Some data; mime_type = Some mime_type }
      | Resource resource -> { (line Resource) with resource = Some resource })
end

module Called = struct
  type outcome = Done | Failed

  type t = { content : Part.t list; structured : Derived.Foreign.t option; outcome : outcome }

  (** The answer as it is written. *)
  module Line = struct
    type t = {
      content : Part.t list; [@json.default []]
      structured_content : Derived.Foreign.t option; [@key "structuredContent"] [@option] [@drop_default]
      is_error : bool option; [@key "isError"] [@option] [@drop_default]
    }
    [@@deriving json]
  end

  let of_json json =
    let line = Line.of_json json in
    { content = line.content; structured = line.structured_content; outcome = (match line.is_error with Some true -> Failed | Some false | None -> Done) }

  let to_json { content; structured; outcome } =
    Line.to_json { content; structured_content = structured; is_error = Some (match outcome with Done -> false | Failed -> true) }
end
