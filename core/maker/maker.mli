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
    for the core to build, a build that broke and goes back to the model, a trial on live data, what the critic
    dismissed and saw in a round (asked only when a must-fix or should-fix finding was measured), a round of the self-review, the model fixing what it found, and the round kept when
    it was not the last. *)
type progress =
  | Asked of { attempt : int }
  | Answered of { attempt : int; input : int; output : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Tried of { attempt : int; widget : Protocol.widget_id; trial : Trial.t }
  | Reviewed of { round : int; widget : Protocol.widget_id; tally : Design.Rounds.tally }
  | Criticising of { round : int; widget : Protocol.widget_id }
  | Criticised of { round : int; widget : Protocol.widget_id; dismissed : int; seen : int }
  | Fixing of { round : int; widget : Protocol.widget_id }
  | Kept of { round : int; widget : Protocol.widget_id }

(** What the model starts from: nothing, or a widget it changes in place, with its whole source. *)
type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

(** What the maker checks a built widget with: what it shows once its sources answered, and the design studio that shoots
    it at a dock's and a tab's size, critiques the shots and asks a critic apart from the author, for this caller, and
    what resolves each time the person asks it to try what it waits on again. *)
type bench = {
  sight : Protocol.widget_id -> Widgets.Host.sighting option Lwt.t;
  outlines : unit -> string list;  (** The Elm a model reads of the modules a widget calls besides the core's library. *)
  studio : Studio.t;
  caller : Studio.caller;
  again : unit -> unit Lwt.t;
}

val made :
  Log.t ->
  skills:Skills.Catalog.roots ->
  folder:string ->
  on:(progress -> unit Lwt.t) ->
  basis:basis ->
  bench:bench ->
  tuning:Tuning.t ->
  Model.t ->
  string ->
  (made, Protocol.problem) result Lwt.t

(** One line on how the self-review went: "Checked: no must-fix findings", or what is left. *)
val checked_line : checked -> string

val ask :
  Log.t -> project:string -> skills:Skills.Catalog.roots -> bench:bench -> reply:(Protocol.reply -> unit Lwt.t) -> string -> unit Lwt.t

val wish : string -> string option
