(** The model that writes widgets and runs agents, as [.teaide/model.json] names it. When [TEAIDE_RECORD] names a file,
    every reply is also written into it as a replay script, the turn where a replay of the same cue finds it, with its
    usage and an estimate from the prompt's size. *)

type t

(** What a turn belongs to; a replay script finds its recorded replies by it. *)
type cue =
  | Widget of { wish : string }  (** A widget the person asked for, in their words. *)
  | Planning of { goal : string }  (** The planner of a goal. *)
  | Doing of { goal : string; part : string; round : int }  (** One part of a goal, after [round] returns. *)
  | Asking of { question : string }  (** A read-only question about the project. *)
  | Arranging of { words : string }  (** A change of the person's arrangement of TeaIDE, in their words. *)
  | Resolving of { words : string }  (** What the person's words name, against a slice of the self map. *)
  | Critiquing of { subject : string }  (** A design critic apart from the author, on what it is shown: [subject] names the work and the question. *)

val read : project:string -> (t, [> `Model of Protocol.model_setup ]) result

val adopted : from:string -> into:string -> (unit, string) result
val read_for : project:string -> Protocol.session_ref option -> (t, [> `Model of Protocol.model_setup ]) result
val carry : from:string -> into:string -> Protocol.session_ref -> (unit, string) result
val key_state : project:string -> Protocol.model_key

(** A model the project set up, as an agent people call by name in a room: its name, brand and model's label. A replay
    takes its name, brand and label from its script's [agent] object. *)
type agent = { name : string; brand : string; label : string; model : t }

val agents : project:string -> agent list

(** The agent of a model the project set up; none for any other choice. *)
val connected : project:string -> Protocol.configured_model -> agent option

(** The agent of any model a chat could pick; none for one that cannot run here. *)
val agent_of : project:string -> Protocol.configured_model -> agent option

(** What the project set up, as it is chosen. *)
val connections : project:string -> (Protocol.configured_model * agent) list

(** The agent of the model a chat answers with: its own choice, else the project's. *)
val chat_agent : project:string -> Protocol.session_ref -> agent option

(** Whether a provider at its own address has a key, kept or in its variable. *)
val brand_key_state : project:string -> Protocol.model_brand -> Protocol.model_key

(** Whether an OpenAI-compatible endpoint has a key, kept or in the environment; a local one needs none. *)
val endpoint_key_state : project:string -> Protocol.model_key
val turn_selection : project:string -> Protocol.session_ref -> [ `Chat of t | `Project of t ] option
(** Asks the programs and the key for the models they offer, unless that was done lately; [settings_command] then tells them. *)
val offered : project:string -> [ `Changed | `Same ] Lwt.t

(** The model a chat answers with: its own choice, else the project's. *)
val current : project:string -> Protocol.session_ref -> Protocol.configured_model option

val pick : project:string -> Protocol.session_ref -> Protocol.configured_model -> (unit, string) result

(** The models a chat can go on with: what the set up providers offer, its own provider's first, and what is set up itself. *)
val pickable : project:string -> Protocol.session_ref -> Protocol.configured_model Model_name.candidate list

val settings_command : project:string -> Protocol.command -> Protocol.reply option
(** The model's name; with [cue], a Codex plan shows the effort a turn of that cue runs at. *)
val name : ?cue:cue -> t -> string

val chosen : t -> string

val absent : t
val working_in : t -> folder:string -> t

(** The same provider with these skills of the person's disabled: Codex's app server starts with [skills.config] naming
    each off (verified on codex-cli 0.177), Claude Code's live process with [skillOverrides] setting each off (verified
    on Claude Code 2.1.346); other providers are left as they are. *)
val without_skills : t -> string list -> t

(** TeaIDE's tools for a native turn: an MCP server the agent starts over stdio, a program and its arguments. *)
type tools = { command : string; args : string list }

(** A chat's turn on a runtime that keeps its own sessions: the live processes, the chat, how its next turn meets its
    runtime, how to open TeaIDE's MCP server for a process that starts (and stop it with the process), and where the
    turn left the session. *)
type chat = {
  live : Runtimes.Live.t;
  conversation : string;
  next : Native_session.next;
  tools : unit -> (tools * (unit -> unit Lwt.t), string) result Lwt.t;
  settled : Native_session.place -> unit;
  servers : Runtimes.Own_server.reach;  (** The MCP servers the person set up for the runtime itself. *)
  own : Runtimes.Own_tools.reach;  (** The runtime's own shell, edits and web. *)
}

(** How a chat's turn reaches TeaIDE's tools: as MCP calls of a runtime that runs natively with its own sessions
    (Claude Code, Codex's app server), or as the calls of a teagent program (every other provider). *)
type chat_transport = Native | Hosted
val chat_transport : t -> chat_transport

(** The runtime that keeps this provider's sessions, if it has one. *)
val runtime : t -> Native_session.runtime option

(** Whether this machine's runtime can work with its own tools in a chat. *)
val own_tools : t -> Runtimes.Own_tools.fit option Lwt.t

(** What pays for its turns, read where it runs: a plan answers only the person signed in to it. *)
val backing : t -> Backing.t
val actions : t -> Protocol.provider_action list

(** The same provider on the model of this name: the API's model, or the command's [--model] (added for [claude]);
    a replay is left as it is, and Codex or an OpenAI-compatible endpoint keep theirs for a Claude model's name. *)
val named : t -> string -> t

val longest : int

(** The seconds the provider keeps a prompt cached after a turn uses it: five minutes, Anthropic's default, for all. *)
val cache_life : t -> float

(** Whether a turn's tokens are what the provider reported, or an estimate from the length of the text. *)
type counted = Reported | Estimated

(** A turn's reply, how its tokens were counted, the thinking the model showed before it, and the dollars the runtime
    estimated for it, when it says (Claude Code's [total_cost_usd]). *)
type answer = { reply : Llm.reply; counted : counted; thinking : string; cost : float option }

(** One turn, its reply cut at [limit] tokens written; [heard] gets its thinking and text as they stream. [stable] is
    the start of the system prompt that stays the same from one ask to the next, before [system]: the API caches it,
    the conversation's first message and the conversation after it. [tools] is TeaIDE's MCP server for a native turn.
    With [chat], a provider with a runtime runs the turn in the chat's live process and session; [history] is then what
    the session has not heard yet, and [stable], for Claude Code, its system prompt. *)
(** A model TeaIDE's own helpers may run on: the widget maker, the critic, planners, parts, arrangers and any turn
    outside a chat's own Claude Code or Codex session. One on a key, or, in a development build only, one on the
    person's Claude or ChatGPT plan login. *)
type helper

(** The helper this model is in this build; a plan login in a release build is [Helpers_need_key]. *)
val helper : Build.t -> t -> (helper, [> `Model of Protocol.model_setup ]) result

val helping : helper -> t

(** Who does a goal's work: the person's own Claude Code or Codex, each turn in a live session of its own, or a helper. *)
type worker = Own of { model : t; runtime : Native_session.runtime } | Helped of helper

val worker : Build.t -> t -> (worker, [> `Model of Protocol.model_setup ]) result
val working : worker -> t

(** What the person reads when a helper has no model on a key. *)
val helpers_need_key : string

(** A provider's failure as the protocol tells it. *)
val failed : Streaming.Failure.t -> Protocol.model_fault

(** The rule every turn's [system] ends with: what the person reads is in the language of their latest message. *)
val in_their_language : string

(** One turn, as {!helper} allows outside a chat's own session: a plan login with no [chat] in a release build is
    [Helper_on_plan]; its [system] ends with {!in_their_language}. *)
val turn :
  t ->
  cue:cue ->
  ?stable:string ->
  ?heard:(Streaming.Event.t -> unit) ->
  ?control:((string -> (unit, string) result Lwt.t) option -> unit) ->
  ?action:Protocol.provider_action ->
  ?tools:tools ->
  ?chat:chat ->
  limit:int ->
  system:string ->
  Llm.message list ->
  (answer, [> `Model of Protocol.model_fault ]) result Lwt.t
val content : project:string -> Llm.message -> Streaming.Block.content

(** The Messages API's system and messages for a turn. With [stable], the system is [stable] alone and [varying] leads
    the last message, so the system, the first message and the conversation up to the last reply are cache points
    that read back on the next turn; without it, [varying] is the cached system. *)
type conversation = { system : Streaming.Block.t list; messages : Streaming.Block.message list }

val conversation : project:string -> ?stable:string -> varying:string -> Llm.message list -> conversation
