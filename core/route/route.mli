(** Where a goal belongs, as its words tell before any model reads them: the person's TeaIDE (a widget, a view, a
    layout, a shortcut), the project's code, or unclear, which the planner decides. *)

type t =
  | Workspace of { place : Protocol.workspace_place; surface : Protocol.workspace_surface }
  | Project
  | Unclear

val hinted : string -> t
