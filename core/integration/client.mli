(** One live connection to an MCP server. *)

type t

(** Whether a tool only reads, from MCP's [readOnlyHint]; a tool without the hint changes. *)
type access = Reads | Changes

type tool = { name : string; about : string; access : access; schema : Yojson.Safe.t }

val connect : cwd:string -> path:string list -> Config.transport -> (t * tool list, string) result Lwt.t
val call : t -> string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t
