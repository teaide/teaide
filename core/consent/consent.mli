(** The person's yes to a call that cannot be taken back, for agents and widgets alike: a
    consent card in the review queue, and what was granted for a whole goal or widget. All of
    it is a fold of the log. A call is steered when text from outside reached its arguments or
    the choice to make it: an answer of a call [untrusted] names (a name covers its module's
    calls) or of [fetch], or a file read or searched under a root it names. A card is open while somebody waits for its
    answer: cancelling the last of its asks takes it back, journaled as [Grant_revoked]. *)

(** What the person is asked (R-T142). *)
type question =
  | Plain of Protocol.consent_call  (** "Always" answers it: for the same call, or a shell command by {!Shell_grant} in the project. *)
  | Steered of { call : Protocol.consent_call; by : string * string list }
      (** It follows text from outside, which the calls [by] brought; only the person answers it, every time. *)

val steering : untrusted:Handler.outside list -> Value.source list -> Protocol.consent_call -> question

val teagent : Device.question -> question

(** What a call can do, as its consent card says it: [Call_reads] for a terminal command {!Shell_reach} reads as
    reading (every command one TeaIDE knows reads, writes only to [/dev/null] or a temp folder the script made) and
    for a typed project command declared [reads]; every other call changes something (D111, D112). *)
val reach : Protocol.consent_call -> Protocol.call_reach

(** Where a widget's program comes from, as far as consent goes (docs/decisions.md, D103). *)
type provenance =
  | Shipped  (** A workspace pack TeaIDE was started with, or a project's copy of one, the same byte for byte. *)
  | Made  (** The person's config folder, where the maker saves an LLM's widgets too: it asks like [Foreign]. *)
  | Foreign  (** The project's folders, a store app, or an app by someone else. *)
  | Serving of string
      (** A store app whose install card named the MCP server it brings, the integration [name]: the person's own input
          runs that server's calls as them, as in a [Shipped] widget; every other call asks like [Foreign]. *)

(** Whether a person's role lets them run changing tools directly, as [tool.call] needs (the Steer right). *)
type hand = Steers | Looks

(** What set a widget's call going. *)
type cause =
  | Input of { by : Protocol.steerer; control : Yojson.Safe.t; hand : hand }
      (** The update that handled the person's own click, key or submit at [control], a path of the widget's tree. *)
  | Unattended  (** Its init, a source it listens to, or a timer. *)

(** Who answers for a widget's call. *)
type answerer =
  | Person of Protocol.steerer  (** The person whose own input in a [Shipped] widget made it: it runs as them, with no card. *)
  | Card  (** A consent card at the control that asked, or at the widget; a widget's identical open question shares it. *)

val answerer : provenance -> cause -> question -> answerer

(** A widget's call: the widget, its title as the person sees it, where its program comes from, and what set it going. *)
type widget = { widget : Protocol.widget_id; title : string; provenance : provenance; cause : cause }

(** How a question is put: from the call itself, or in words already written for it. *)
type wording = From_call | Worded of string

(** What a tool does, from its MCP name: ["pull_request_read"] is ["pull request read"]. *)
val action : string -> string

(** A tool's call in plain words: who asks, the app's title, the tool's MCP name and what MCP says of it. *)
val tool_said : who:string -> app:string -> tool:string -> about:string -> string

val widget_gated : ?question:Protocol.question_id -> Log.t -> session:Protocol.session_id -> widget -> wording:wording -> question -> (unit -> 'a Lwt.t) -> ('a, [> `Declined ]) result Lwt.t

val widget_ask : ?question:Protocol.question_id -> Log.t -> session:Protocol.session_id -> widget -> wording:wording -> question -> Device.consent Lwt.t

(** What the person's "Always" already answers for the widget, with nobody asked. *)
val widget_remembered : Log.t -> widget -> question -> unit option

val offer : Log.t -> session:Protocol.session_id -> Protocol.asker -> Protocol.consent_call -> unit

(** Who waited for a card and is gone: a turn that ended, or everybody of the run before this one. An offer ({!offer}) waits
    for the person alone, so it outlives the run. *)
type gone = Turn of Protocol.question_id | Last_run

val withdraw : Log.t -> session:Protocol.session_id -> gone -> unit

val ask : ?question:Protocol.question_id -> Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> Device.consent Lwt.t

(** As [ask], the card saying [said]: the caller's own plain words, its first line what the call does and the rest the
    details behind a disclosure. *)
val ask_worded : Log.t -> session:Protocol.session_id -> Protocol.asker -> said:string -> question -> Device.consent Lwt.t

val gated :
  Log.t -> session:Protocol.session_id -> Protocol.asker -> question -> (unit -> 'a Lwt.t) -> ('a, [> `Declined ]) result Lwt.t

(** A card saying [said] that nothing remembered answers: the person's own answer, once, always or deny, for the caller
    to keep. *)
val granted : Log.t -> session:Protocol.session_id -> Protocol.asker -> said:string -> Protocol.consent_call -> Protocol.grant Lwt.t
