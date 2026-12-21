(** TeaIDE's file and command tools for a chat's own Claude Code or Codex session, called through the module
    [Session]: each call is the teagent tool of the same name, performed under the chat's turn. *)

(** The surface with these tools after its own. *)
val surface : Integration.Surface.t -> Integration.Surface.t

(** The teagent tool a call of one of these tools asks for, or its refusal of the arguments; none for another tool. *)
val called : Integration.Surface.entry -> Yojson.Safe.t -> (Value.tool, Value.t) result option
