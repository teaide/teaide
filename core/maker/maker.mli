(** Widgets written by a model from a person's words: the model writes Dartea, the core builds it, runs it once
    against the live integrations, shoots it at a dock's and a tab's size and critiques the shots; build errors, data
    that did not fit and what the critique found go back to the model, and the best version is kept. *)

(** A made widget run once against the live integrations: what it showed on its first data, as the maker judges it. *)
module Trial : sig
  type t =
    | Fine
    | Garbled of string  (** Data did not fit what the widget decodes it into: the line it drew. *)
    | Failing of string  (** It shows an error: its title and text. *)
    | Empty of string  (** It shows an empty state although its sources answered: the state's title and text. *)
    | Silent of string list  (** These sources never answered. *)

  val judged : fed:string list -> silent:string list -> Yojson.Safe.t -> t

  (** What to tell the model of a trial that did not go well; nothing for [Fine] and [Silent]. *)
  val retry : t -> string option

  val describe : t -> string
end

(** What the self-review came to: nothing left to fix, the must-fix and should-fix findings left, or why it could not
    shoot the widget. *)
type checked = Clean | Left of Design.Critique.finding list | Unchecked of string

(** What making a widget came to: a widget that runs, with how its trial and its self-review went, or the
    integration its data needs first. *)
type made = Made of { widget : Protocol.widget_id; trial : Trial.t; checked : checked } | Needs of string

(** How far making a widget got: the model asked for an attempt, its answer with the tokens it took, a module written
    for the core to build, a build that broke and goes back to the model, a trial on live data, a round of the
    self-review, the model fixing what it found, and the round kept when it was not the last. *)
type progress =
  | Asked of { attempt : int }
  | Answered of { attempt : int; input : int; output : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Tried of { attempt : int; widget : Protocol.widget_id; trial : Trial.t }
  | Reviewed of { round : int; widget : Protocol.widget_id; tally : Design.Rounds.tally }
  | Fixing of { round : int; widget : Protocol.widget_id }
  | Kept of { round : int; widget : Protocol.widget_id }

(** What the model starts from: nothing, or a widget it changes in place, with its whole source. *)
type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

(** What the maker checks a built widget with: what it shows once its sources answered, and shots of it at a dock's
    and a tab's size with the critique's findings. *)
type bench = {
  sight : Protocol.widget_id -> Widgets.Host.sighting option Lwt.t;
  shoot : Protocol.widget_id -> label:string -> (Studio.shot list, [ `Browser of Design.Browser.error ]) result Lwt.t;
}

val made :
  Log.t ->
  project:string ->
  skills:Skills.Catalog.roots ->
  folder:string ->
  on:(progress -> unit Lwt.t) ->
  basis:basis ->
  bench:bench ->
  Model.t ->
  string ->
  (made, Protocol.problem) result Lwt.t

(** One line on how the self-review went: "Checked: no must-fix findings", or what is left. *)
val checked_line : checked -> string

val ask :
  Log.t -> project:string -> skills:Skills.Catalog.roots -> bench:bench -> reply:(Protocol.reply -> unit Lwt.t) -> string -> unit Lwt.t

val wish : string -> string option

(** Shots of a widget at a dock's size (288 px wide) and a tab's (960 px), measured and critiqued, taken for a caller. *)
val shots :
  Studio.t -> Studio.caller -> Protocol.widget_id -> label:string -> (Studio.shot list, [ `Browser of Design.Browser.error ]) result Lwt.t
