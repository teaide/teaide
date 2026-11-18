(** The integrations the core runs: their connections, the data widgets read from them, and the
    call modules widgets act through. *)

type t

(** Why a tool cannot be reached, with what was asked for. *)
type missing = No_integration of string | Not_connected of string | No_tool of { integration : string; tool : string }

(** A tool as a widget reaches it: its integration's title, the module and function it is called through, and what MCP says of it. *)
type reach = { title : string; module_name : string; call : string; tool : Client.tool }

val start : project:string -> path:string list -> t
val near : string -> string list
val devices : t -> Device.t list
val generation : t -> int
val read : t -> string list -> (string * Yojson.Safe.t) list
val keep : t -> string list -> unit
val tool : t -> integration:string -> tool:string -> (reach, [> `Hub of missing ]) result
val answer : t -> name:string -> Value.t -> (Value.t, Value.t) result Lwt.t option
val consent : t -> string -> Device.consent
val changed : t -> unit Lwt.t
val connected : t -> unit Lwt.t
val call : t -> integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t
