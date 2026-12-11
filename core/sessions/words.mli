(** What the person's words to a session ask of it, read before any model sees them: a change of its settings, a
    follow-up addressed to one of its agents ([@title …]), a question about TeaIDE or the project ("which widget was made
    last", "какой виджет сделан последним"; not a request put as one, "can you…", "можешь…"), or a plain follow-up.
    English and Russian. *)

(** What runs without asking, in the person's words. *)
type grant = Tests | Builds | Command of string

(** A change of the session's settings. *)
type setting =
  | Cheaper_model
  | Use_model of string
  | Budget of int
  | Run_freely of grant
  | Ask_first of grant
  | Land_in of Protocol.workspace_place

type t = Setting of setting | Addressed of { name : string; rest : string } | Question of string | Follow of string

type scope = Standalone | Conversation

val read : ?scope:scope -> string -> t
val lowered : string -> string
val unordered : string -> string list
val tokens : string -> int option
