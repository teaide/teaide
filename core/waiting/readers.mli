(** Each source's own "what needs me", read through its official MCP tools with the person's own sign-in. *)

(** An integration's tool called with its arguments: its answer, or why there is none. *)
type call = integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t

(** The text itself, or its first characters within the size and a sign that more was left out. *)
val clipped : Utf8.Size.t -> string -> string

val title : Protocol.waiting_source -> string

val words : Protocol.waiting_kind -> string
val read : call -> Protocol.waiting_source -> (Protocol.waiting_item list, string) result Lwt.t

val detailed : call -> Protocol.waiting_item -> Protocol.waiting_item Lwt.t
