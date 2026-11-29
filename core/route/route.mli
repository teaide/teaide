(** Where a goal belongs, as its words tell before any model reads them: the person's TeaIDE (a widget, a view, a
    layout, a shortcut), the project's code, or unclear, which the planner decides. *)

type t =
  | Workspace of { place : Protocol.workspace_place; surface : Protocol.workspace_surface }
  | Project
  | Unclear

(** The words that route a goal before any model reads it. *)
type hints =
  | Stock  (** The words below. *)
  | Planner_only  (** None: every goal goes to the planner. *)
  | Widened of { workspace : string list; project : string list }
      (** The stock words and these, each the start of a word: more that name the person's TeaIDE, more that name the
          project's code. *)

val hints_of_json : Yojson.Safe.t -> hints option
val json_of_hints : hints -> Yojson.Safe.t
val hinted : hints -> string -> t
