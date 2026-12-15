(** MCP's messages (modelcontextprotocol.io) as TeaIDE's servers write them and as another server's are read: a field
    that does not fit is absent, an element that does not fit is left out. *)

(** A program as [initialize] names it. *)
module Info : sig
  type t = { name : string; version : string option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** What a server says of one of its lists: whether it can be subscribed to, and whether it changes in a session. *)
module Listing : sig
  type t = { subscribe : bool option; list_changed : bool option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

module Capabilities : sig
  type t = { tools : Listing.t option; resources : Listing.t option; prompts : Listing.t option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The parameters of [initialize]. *)
module Initialize : sig
  type t = { protocol_version : string option; capabilities : Capabilities.t option; client_info : Info.t option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The answer to [initialize]. *)
module Initialized : sig
  type t = { protocol_version : string option; capabilities : Capabilities.t option; server_info : Info.t option; instructions : string option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** A tool as [tools/list] gives it. *)
module Tool : sig
  type annotations = { read_only_hint : bool option }

  type t = {
    name : string;
    description : string option;
    input_schema : Derived.Foreign.t option;
    output_schema : Derived.Foreign.t option;
    annotations : annotations option;
  }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The parameters of [tools/list]: the page after this cursor. *)
module Page : sig
  type t = { cursor : string option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The answer to [tools/list], and the cursor of the next page. *)
module Tools : sig
  type t = { tools : Tool.t list; next_cursor : string option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** The parameters of [tools/call]. *)
module Call : sig
  (** What the call carries beside its arguments. *)
  type meta = { traceparent : string }

  type t = { name : string option; arguments : Derived.Foreign.t option; meta : meta option }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** One part of what a tool answers. *)
module Part : sig
  (** A document a part embeds, its contents in words. *)
  type resource = { uri : string option; mime_type : string option; text : string option }

  type t = Text of string | Image of { mime_type : string; data : string } | Resource of resource

  val resource_to_json : resource -> Yojson.Basic.t

  (** Raises [Jsonkit.Of_json_error] for a part of another kind, which a list leaves out. *)
  val of_json : Yojson.Basic.t -> t

  val to_json : t -> Yojson.Basic.t
end

(** The answer to [tools/call]. *)
module Called : sig
  (** Whether the tool failed, as [isError] says. *)
  type outcome = Done | Failed

  type t = { content : Part.t list; structured : Derived.Foreign.t option; outcome : outcome }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end
