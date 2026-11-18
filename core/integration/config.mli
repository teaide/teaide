(** The project's integrations, as [.teaide/integrations.json] describes them. *)

(** How the core reaches one integration. *)
type transport =
  | Stdio of { command : string; args : string list; env : (string * string) list }
  | Http of { url : string; token : string option }  (** MCP over Streamable HTTP. *)

(** Which way an integration runs now. *)
type use =
  | Demo of transport
  | Live of transport
  | Off of string  (** Why it does not run. *)

(** What turning an integration on takes: secrets, where it lives, and its docs. *)
type live = { needs : string list; reach : string; docs : string }

type t = { name : string; title : string; category : string; use : use; live : live }

val parse : Yojson.Safe.t -> (t list, [> `Config of string ]) result
