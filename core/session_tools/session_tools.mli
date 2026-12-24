(** TeaIDE's file and command tools for a chat's own Claude Code or Codex session, called through the module
    [Session]: each call is the teagent tool of the same name, performed under the chat's turn. *)

(** The surface with these tools after its own. *)
val surface : Integration.Surface.t -> Integration.Surface.t

(** Only those that read. *)
val reading : Integration.Surface.t

(** The teagent tool a call of one of these tools asks for, or its refusal of the arguments; none for another tool. *)
val called : Integration.Surface.entry -> Yojson.Safe.t -> (Value.tool, Value.t) result option

module Widget : sig
  type build = { name : string; source : string }
  type look = { name : string; width : Derived.Number.t }
  type event = { path : Derived.Foreign.t list; text : string option }
  type act = { name : string; event : event }
  type library = { page : string option }
  type request = Build of build | Look of look | Act of act | Library of library

  (** What a call of one of these tools does. *)
  type step = Building | Looking | Testing | Reading

  type frame = { tree : Derived.Foreign.t; parts : Derived.Foreign.t list }

  type build_result =
    | Compile_failed of { report : string }
    | Stopped of { failure : Derived.Foreign.t }
    | Running of frame

  type act_result = Changed of frame | Unchanged of frame | Needs_person of frame | Failed of { report : string }
  type look_result = { shot : string; findings : string list }
  type page = { name : string; about : string }
  type library_result = Pages of { pages : page list } | Page of { name : string; text : string }

  val build_result_of_json : Yojson.Basic.t -> build_result
  val build_result_to_json : build_result -> Yojson.Basic.t
  val act_result_of_json : Yojson.Basic.t -> act_result
  val act_result_to_json : act_result -> Yojson.Basic.t
  val look_result_of_json : Yojson.Basic.t -> look_result
  val look_result_to_json : look_result -> Yojson.Basic.t
  val library_result_of_json : Yojson.Basic.t -> library_result
  val library_result_to_json : library_result -> Yojson.Basic.t

  val surface : Integration.Surface.t -> Integration.Surface.t
  val called : string -> Yojson.Safe.t -> (step * request, Value.t) result option

  (** What a call the model has begun to write will do, by the tool's MCP name. *)
  val step_of : string -> step option
end

module Declaration : sig
  val surface : Integration.Surface.t -> Integration.Surface.t
  val called : string -> Yojson.Safe.t -> (Project_command.proposal, Value.t) result option
end
