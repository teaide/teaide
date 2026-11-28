(** Widgets written by a model from a person's words: the model writes Dartea, the core builds it,
    and build errors go back to the model until the widget runs. *)

(** What making a widget came to: a widget that runs, or the integration its data needs first. *)
type made = Made of Protocol.widget_id | Needs of string

(** How far making a widget got: the model asked for an attempt, its answer with the tokens it took, a module written
    for the core to build, a build that broke and goes back to the model. *)
type progress =
  | Asked of { attempt : int }
  | Answered of { attempt : int; input : int; output : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }

(** What the model starts from: nothing, or a widget it changes in place, with its whole source. *)
type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

val made :
  Log.t ->
  project:string ->
  skills:Skills.Catalog.roots ->
  folder:string ->
  on:(progress -> unit Lwt.t) ->
  basis:basis ->
  Model.t ->
  string ->
  (made, Protocol.problem) result Lwt.t

val ask : Log.t -> project:string -> skills:Skills.Catalog.roots -> reply:(Protocol.reply -> unit Lwt.t) -> string -> unit Lwt.t
val wish : string -> string option
