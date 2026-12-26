(** Codex's app server over its wire, kept for as long as its chat is live: threads persist on Codex's side, a chat's
    next turn resumes its thread, and a fork of the chat forks the thread at a turn. Codex's own web
    search, apps, plugins and hooks are off, and its shell and edits too unless [turn] opens them. The person's AGENTS.md and skills stay as Codex finds them from [cwd], but
    every MCP server of the person's that [config/read] names for [cwd] starts disabled: only TeaIDE's [tools] run, when
    given, a program and its arguments that Codex starts over stdio and calls without asking, since TeaIDE asks for
    consent. A Codex that will not show its configuration runs no turn. *)

type t

type steer = string -> (unit, string) result Lwt.t

(** What a turn asks: words with the local images that go with them, or Codex's own review of the working tree. *)
type operation = Prompt of { text : string; images : string list } | Review_working_tree

(** Whether a new thread is written to Codex's sessions: a chat's is; a turn that belongs to no chat, TeaIDE's own
    helper on the person's Codex login, is not, and only a development build may make one. *)
type kept = Kept | Ephemeral of Build.development

(** The thread a turn runs on: a new one, a thread to resume (unless this server has it loaded), or a new thread
    forked from [parent] through its turn [through]. *)
type thread = Fresh of kept | Resumed of string | Forked of { parent : string; through : string }

type settings = { cwd : string; model : string option; effort : string; tools : (string * string list) option }

(** A finished turn: the reply, the thread it ran on and Codex's id of the turn. *)
type turned = { reply : Streaming.Reply.t; thread : string; turn : string }

(** The server on this wire, once it answered [initialize]. *)
val opened : Wire.t -> (t, Problem.t) result Lwt.t

(** The models this Codex offers the person, its default first. *)
val models : t -> (Offered.t list, Problem.t) result Lwt.t

(** One turn, one at a time per server. Cancelling it interrupts the turn and keeps the server. A call
    of the person's own servers that Codex holds, as one that may change something, waits for the answer. *)
val turn :
  ?servers:Own_server.reach ->
  ?own:Own_tools.reach ->
  t ->
  settings ->
  thread:thread ->
  operation:operation ->
  heard:(Streaming.Event.t -> unit) ->
  control:(steer option -> unit) ->
  (turned, Problem.t) result Lwt.t

(** Whether the wire is still open. *)
val live : t -> [ `Live | `Closed ]

val closed : t -> unit Lwt.t
