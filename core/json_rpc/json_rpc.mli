(** A JSON-RPC 2.0 message as MCP and Codex's app server write it: a request, a notification or an answer. A message of
    another program is read for what it has, and what does not fit is absent. *)

type version = V2

(** What went wrong, in an answer. *)
type fault = { code : int option; message : string option }

type t = {
  jsonrpc : version option;  (** Codex leaves it out. *)
  id : Derived.Foreign.t option;  (** A number, a text, or null in the answer to what could not be read; a notification has none. *)
  method_ : string option;
  params : Derived.Foreign.t option;
  result : Derived.Foreign.t option;
  error : fault option;
}

val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t

val request : id:int -> ?params:Yojson.Basic.t -> string -> t
val notification : ?params:Yojson.Basic.t -> string -> t
val refusal : id:Derived.Foreign.t -> code:int -> string -> t
