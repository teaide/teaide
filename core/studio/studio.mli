(** The core-hosted [design] integration. [search] ranks the design data of the built-in [ui-ux-pro-max] skill;
    [screenshot] and [critique] draw a loopback page, a file of the caller's tree or a widget TeaIDE runs in a headless
    Chrome at the viewports asked for. Shots are kept in [.teaide/design/shots/] and logged as [design.shot], a
    critique as [design.critiqued], so the review shows both; every answer carries the marker that shows a shot to
    the model. *)

type t

(** Who calls: the person (the palette, widgets), whose critic turns run under a bounded job of the core's root; or an agent,
    with its tree, the changes it has staged there, and how its goal's job meters a model's turns. *)
type caller =
  | Person
  | Agent of { agent : Protocol.agent_id; tree : string; staged : (string * string option) list; meter : Model.t -> Servers.Meter.t }

val create : Log.t -> session:Protocol.session_id -> project:string -> core:Servers.Core.t -> data:string -> shell:string Lwt.t -> t
(** What [design.search] searches, and what its call takes. *)
type domain = Style | Palette | Typography | Ux | Chart | Product | Stack

type searching = { domain : domain; query : string option; stack : string option; limit : int option; row : int option }

val searching_of_json : Yojson.Basic.t -> searching
val searching_to_json : searching -> Yojson.Basic.t
val serve : t -> caller -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t

(** A shot taken, kept and logged: its id, its viewport, what the critique found when it was measured, and the
    requests the page made that were refused. *)
type shot = { id : Design.Shot.Id.t; viewport : Design.Shot.Viewport.t; findings : Design.Critique.finding list option; blocked : string list }

val shoot :
  t ->
  caller ->
  Design.Target.t ->
  label:string ->
  Design.Browser.look ->
  Design.Shot.Viewport.t list ->
  (Design.Scale.t * shot list, [> `Browser of Design.Browser.error ]) result Lwt.t
val host : t -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
val png : t -> string -> string option

(** What a critic apart from the author made of shots of one target: the measured findings that stand, the defects
    it saw that no measurement names, each checked at its point and kept as [Verify]. *)
type criticism = { standing : Design.Critique.finding list; seen : Design.Critique.finding list }

val criticise :
  t ->
  caller ->
  Servers.Meter.t ->
  subject:string ->
  Design.Target.t ->
  Design.Shot.Viewport.t ->
  shots:Design.Shot.Id.t list ->
  Design.Critique.finding list ->
  (criticism, [> `Model of Protocol.model_fault | `Killed of string | `Critic of string | `Browser of Design.Browser.error ]) result Lwt.t

(** Which of two versions the critic prefers, asked in both orders: the one it picks both times, else [Neither]. *)
val preferred :
  Servers.Meter.t -> subject:string -> first:Design.Shot.Id.t list -> second:Design.Shot.Id.t list -> Design.Rounds.preference Lwt.t
