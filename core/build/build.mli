(** What built this program, fixed when it is compiled: [dune build --profile release] for what people download, any
    other profile for our own builds, the playground and the tests. No setting or variable changes it. *)

(** A development build's evidence: only a development build has a value of it. *)
type development

type t =
  | Release  (** What people download. *)
  | Development of development  (** Our own builds, the playground and the tests. *)

val current : t

(** Who makes a code edit asked of a chat on the person's own Claude Code or Codex. *)
type code_edits =
  | Through_work  (** The chat starts work with [start_work]: planner, parts and judge. *)
  | In_session  (** The chat's own session, through TeaIDE's file and command tools, each a teagent call. *)

val code_edits : code_edits
