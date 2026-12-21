(** Widgets written by a model from a person's words: the model writes Dartea, the core builds it, runs it once
    against the live integrations, shoots it at a dock's and a tab's size and critiques the shots; build errors, data
    that did not fit and what the critique found go back to the model, and the best version is kept. The maker runs as
    a teagent session whose OS is granted the one layer folder it writes into and nothing else: each module it writes
    is a program of that session, and the session's Stop and journal are the maker's. Its turns and the critic's go through
    teagent's model server, held and charged against the goal's job. *)

(** A made widget run once against the live integrations: what it showed on its first data, as the maker judges it. *)
module Trial : sig
  type t =
    | Fine
    | Rendered  (** The widget rendered without a live feed. *)
    | Awaits_person  (** Its lists are empty and it has controls: it waits for the person's first action. *)
    | Unfed  (** Its lists are empty, or no source answered, and it has no controls: live, with no data yet. *)
    | Garbled of string  (** Data did not fit what the widget decodes it into: the line it drew. *)
    | Failing of string  (** It shows an error: its title and text. *)
    | Empty of string  (** It shows an empty state although its sources gave data: the state's title and text. *)
    | Silent of string list  (** These sources never answered. *)
    | Unseen  (** It runs but drew nothing the core could read. *)
    | Overdue of int  (** Its first screen did not come within these seconds. *)

  (** Whether the widget has anything a person presses: keys or buttons. *)
  type hands = Controls | No_controls

  val judged : sources:(string * Widgets.Host.answer) list -> hands:hands -> Yojson.Safe.t -> t

  (** What to tell the model of a trial that did not go well. *)
  val retry : t -> string option

  val describe : t -> string
end

(** The live-data check of a built widget, as a step: checking until it is seen, or overdue once its time runs out. *)
module Check : sig
  type 'seen t = Checking of { waited : float } | Seen of 'seen | Overdue of { limit : float }
  type 'seen signal = Saw of 'seen | Waited of float

  val begun : 'seen t
  val next : limit:float -> 'seen t -> 'seen signal -> 'seen t
end

(** An Elm module a widget imported that widgets do not have ([Time], [Browser], [Process], [Random]), read from a
    build's report, and what does its work in a widget. *)
module Kernel : sig
  type t

  val missing : Protocol.widget_failure -> t option

  (** What to tell the model: the module is not there, and the primitive to use. *)
  val hint : t -> string

  (** What to tell the person, in words: "it uses Time, which widgets do not have". *)
  val plain : t -> string
end

(** What the self-review came to: nothing left to fix, the must-fix and should-fix findings left, or why it could not
    shoot the widget. *)
type checked = Clean | Left of Design.Critique.finding list | Unchecked of string

(** How a written widget fared in the host. *)
type build = Runs | Breaks of Protocol.widget_failure

(** What the host tells of one widget from the moment the maker is about to write it. *)
type watch = {
  built : unit -> build Lwt.t;  (** Resolves once the widget runs or breaks. *)
  failure : unit -> Protocol.widget_failure option;  (** A failure of the widget the host told of since. *)
}

(** Evidence that a widget runs as it is on disk: the host ran it after its last build and told of no failure of it
    since. Only the maker makes one, from the host's word. *)
module Running : sig
  type t

  val widget : t -> Widgets.Layer.Name.t
end

(** Whether a made widget does what the person asked: its first screen, and a judge apart from its author that reads
    the ask beside its source and what it shows. *)
module Purpose : sig
  (** Evidence that a widget does what the person asked: it can change what it shows, and the judge found it does the
      ask. Only the maker makes one. *)
  type serves

  type t =
    | Serves of serves
    | Falls_short of { lacks : string; needs : string }  (** What the person cannot do with it, and what would make it possible. *)
    | Unjudged of string  (** No judge could tell: why. *)

  (** Whether anything can ever change what a widget shows: a source it listens to, or a handler anywhere in its view
      (a control, a key, a clock), which the Widget library names [on…]. *)
  type motion = Still | Stirs

  val motion : sources:(string * Widgets.Host.answer) list -> Yojson.Safe.t -> motion

  (** The judge's answer, as the model gives it. *)
  type verdict = Does | Short of { lacks : string; needs : string }

  val verdict_of_json : Yojson.Basic.t -> verdict
  val verdict_to_json : verdict -> Yojson.Basic.t

  (** How a widget's purpose stands from its motion, when its first screen was seen, and the judge's verdict, asked
      only of a widget that can change. *)
  val judged : motion option -> (unit -> (verdict, string) result Lwt.t) -> t Lwt.t
end

(** What became of a command the maker proposed. *)
type declared =
  | Declared of Project_command.t  (** The person allowed it and the core wrote it to [.teaide/commands.json]. *)
  | Refused of undeclared

and undeclared = Denied | Unwritten of string  (** Why the core could not write it. *)

(** What making a widget came to: a widget that runs in the layer, with how its trial, its self-review and the check of
    its purpose went, or what its data needs first. *)
type made =
  | Made of { running : Running.t; trial : Trial.t; checked : checked; purpose : Purpose.t }
  | Needs of string
  | Undeclared of { title : string; reason : undeclared }  (** The command it proposed was not declared. *)

(** How far making a widget got: the model asked for an attempt and answered it, a module written for the core to
    build, a build that broke and goes back to the model, a trial on live data begun and how it went, the self-review shooting the widget, what else the critic saw in a
    round (asked only when a must-fix or should-fix finding was measured), a round of the self-review, the model fixing
    what it found, the round kept when it was not the last, the widget seen running, and a version that stopped running. *)
type progress =
  | Asked of { attempt : int }
  | Instructed
  | Answered of { attempt : int }
  | Wrote of { attempt : int; widget : Protocol.widget_id }
  | Broke of { attempt : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
  | Trying of { attempt : int; widget : Protocol.widget_id }
  | Tried of { attempt : int; widget : Protocol.widget_id; trial : Trial.t }
  | Shooting of { round : int; widget : Protocol.widget_id }
  | Reviewed of { round : int; widget : Protocol.widget_id; findings : Design.Critique.finding list }
  | Criticising of { round : int; widget : Protocol.widget_id }
  | Criticised of { round : int; widget : Protocol.widget_id; seen : Design.Critique.finding list }
  | Fixing of { round : int; widget : Protocol.widget_id }
  | Kept of { round : int; widget : Protocol.widget_id }
  | Seen_running of { running : Running.t }  (** The widget on disk runs: the host ran it and told of no failure since. *)
  | Stopped_running of { round : int; widget : Protocol.widget_id; failure : Protocol.widget_failure }
      (** The host told of a failure of the version under review after it ran: a must-fix finding. *)
  | Fell_short of { attempt : int; widget : Protocol.widget_id; lacks : string }
      (** The widget does not do what the person asked: a must-fix finding that goes back to the model. *)

(** What the model starts from: nothing, or a widget it changes in place, with its whole source. *)
type basis = New_widget | Changing of { widget : Protocol.widget_id; source : string }

(** What the maker checks a built widget with: the host's word on it, what it shows once its sources answered, the
    design studio that shoots it at a dock's and a tab's size and asks a critic apart from the author, and what
    resolves each time the person asks it to try what it waits on again. *)
type bench = {
  watched : Protocol.widget_id -> watch;
  sight : Protocol.widget_id -> Widgets.Host.sighting option Lwt.t;
  outlines : unit -> string list;  (** The Elm a model reads of the modules a widget calls besides the core's library. *)
  shoot :
    Design.Target.t -> label:string -> Design.Shot.Viewport.t list -> (Studio.shot list, [ `Browser of Design.Browser.error ]) result Lwt.t;
  criticise :
    Servers.Meter.t ->
    subject:string ->
    Design.Target.t ->
    Design.Shot.Viewport.t ->
    shots:Design.Shot.Id.t list ->
    Design.Critique.finding list ->
    (Studio.criticism, [ `Model of Protocol.model_fault | `Killed of string | `Critic of string | `Browser of Design.Browser.error ]) result Lwt.t;
  preferred :
    Servers.Meter.t -> subject:string -> first:Design.Shot.Id.t list -> second:Design.Shot.Id.t list -> Design.Rounds.preference Lwt.t;
  again : unit -> unit Lwt.t;
  look : string -> string;  (** What is at a path of the project, read only: a folder's entries or a file's text. *)
  declare : Project_command.proposal -> declared Lwt.t;  (** Asks the person, and on their yes the core declares it. *)
}

(** Who follows a maker's session: its progress, teagent's events of the session, and what stops it (the goal, the
    agent or the budget). *)
type session = { on : progress -> unit Lwt.t; journal : Session.event -> unit Lwt.t; cancelled : unit Lwt.t; instructions : unit -> string list }

(** How a maker's session ended: with what making came to, stopped from outside, or cut short, with why. *)
type ended = Ended of (made, Protocol.problem) result | Stopped | Cut of string

(** The smallest whole widget, as the maker's brief shows it: a module, [main] built with [Live.program], its update
    and its view. *)
val skeleton : string

val made :
  ?previous:string ->
  skills:Skills.Catalog.roots ->
  layer:Widgets.Layer.t ->
  session:session ->
  basis:basis ->
  bench:bench ->
  tuning:Tuning.t ->
  Servers.Meter.t ->
  string ->
  ended Lwt.t

val explained : Protocol.widget_failure -> string
val broken : Protocol.widget_failure -> string

(** One line on how the self-review went: "Checked: no must-fix findings", or what is left. *)
val checked_line : checked -> string
