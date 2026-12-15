(** A JSON-RPC 2.0 message as MCP and Codex's app server write it. A message of another program is read for what it
    has: what does not fit is absent, and a message is what its fields make it. *)

(** What went wrong, in a refusal. *)
type fault = { code : int option; message : string option }

type t =
  | Request of { id : Derived.Foreign.t; method_ : string; params : Derived.Foreign.t option }
  | Notification of { method_ : string; params : Derived.Foreign.t option }
  | Answer of { id : Derived.Foreign.t; result : Derived.Foreign.t }  (** A result of null when it has none. *)
  | Refusal of { id : Derived.Foreign.t; fault : fault }  (** The id is null when the request could not be read. *)

(** Whether a message says it is JSON-RPC 2.0: MCP's do, Codex's app server leaves it out. *)
type framing = Versioned | Bare

(** The message, or none for JSON that is no message: not an object, or one with no id, method or error. *)
val read : Derived.Foreign.t -> t option

(** The same of a text, which may be no JSON at all. *)
val parsed : string -> t option

val to_json : framing -> t -> Yojson.Basic.t
val request : id:int -> ?params:Yojson.Basic.t -> string -> t
val notification : ?params:Yojson.Basic.t -> string -> t
val answer : id:Derived.Foreign.t -> Yojson.Basic.t -> t
val refusal : id:Derived.Foreign.t -> code:int -> string -> t
