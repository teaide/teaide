(** What a goal's planner answers, typed: where the goal belongs (the person's TeaIDE or the project), and for the
    project the tasks of its agents, each with a short title and a brief that stands on its own; or that there is no
    work. Tasks are never read out of prose: an answer without its JSON block is refused. *)

(** One agent's task: a short title and its brief in Markdown, neither blank. *)
module Task : sig
  type t = private { title : string; brief : string }

  val make : title:string -> brief:string -> t option
  val of_brief : string -> t option
  val planner : t
  val title_of : string -> string
end

type navigation = Open_project | Open_worktree

val progress_line : string -> string option
val public_message : string -> string option

type t =
  | Navigate of { project : string; destination : navigation }
  | One of Task.t
  | Split of { first : Task.t; second : Task.t; rest : Task.t list; why : string }  (** [why] says in one line why. *)
  | No_work of string  (** Why there is nothing to do. *)
  | Workspace of { surface : Protocol.workspace_surface; task : Task.t }  (** For the person's TeaIDE, not the project. *)
  | Ambiguous of { question : string; options : string list }  (** A clarification with optional suggested answers. *)

(** Why an answer is no plan. *)
type refusal =
  | Unfenced  (** No ```json block. *)
  | Unreadable of string  (** The block is not JSON. *)
  | Missing of string  (** A field it must have. *)
  | Unexplained  (** More than one task, and no [split] that says why. *)
  | Unknown_target of string

val fenced : string -> string option
val read : string -> (t, refusal) result
val legacy : string -> Task.t list
val tasks : t -> Task.t list
val explained : refusal -> string
