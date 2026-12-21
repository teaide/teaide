(** TeaIDE's file and command tools for a chat's own Claude Code or Codex session, called through the module
    [Session]: each call is the teagent tool of the same name, performed under the chat's turn. *)

(** The surface with these tools after its own. *)
val surface : Integration.Surface.t -> Integration.Surface.t

(** The teagent tool a call of one of these tools asks for, or its refusal of the arguments; none for another tool. *)
val called : Integration.Surface.entry -> Yojson.Safe.t -> (Value.tool, Value.t) result option

module Widget : sig
  type build = { name : string; source : string }
  type look = { name : string; width : Derived.Number.t }
  type event = { path : Derived.Foreign.t list; text : string option }
  type act = { name : string; event : event }
  type request = Build of build | Look of look | Act of act

  type frame = { tree : Derived.Foreign.t; parts : Derived.Foreign.t list }

  type build_result =
    | Compile_failed of { report : string }
    | Stopped of { failure : Derived.Foreign.t }
    | Running of frame

  type act_result = Changed of frame | Unchanged of frame | Needs_person of frame | Failed of { report : string }
  type look_result = { shot : string; findings : string list }

  val build_result_of_json : Yojson.Basic.t -> build_result
  val build_result_to_json : build_result -> Yojson.Basic.t
  val act_result_of_json : Yojson.Basic.t -> act_result
  val act_result_to_json : act_result -> Yojson.Basic.t
  val look_result_of_json : Yojson.Basic.t -> look_result
  val look_result_to_json : look_result -> Yojson.Basic.t

  val surface : Integration.Surface.t -> Integration.Surface.t
  val called : string -> Yojson.Safe.t -> (request, Value.t) result option
end

module Declaration : sig
  val surface : Integration.Surface.t -> Integration.Surface.t
  val called : string -> Yojson.Safe.t -> (Project_command.proposal, Value.t) result option
end
