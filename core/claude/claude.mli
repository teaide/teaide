(** [claude -p] as TeaIDE runs it, with TeaIDE's prompt and nothing of the person's Claude Code setup: a single turn
    for a model TeaIDE's loop drives, or a chat's live process with its own session. *)

type t

val of_args : program:string -> string list -> t

val named : t -> string -> t
val model : t -> string option
val program : t -> string

val shown : t -> string list

(** The words of every run's command line, its system prompt file named as such: what trusting the folder lets run. *)
val command : t -> string list

(** A run's system prompt and its file, named by the text's digest. *)
type prefix = { file : string; text : string }

(** One run: command line, environment, system prompt and stdin. The environment holds only the path, home and user,
    the temporary folder, the locale, Claude Code's login and endpoint and the proxy from the core's, and the two
    switches that keep the person's CLAUDE.md and memory out. *)
type run = { argv : string list; environment : string array; prefix : prefix; input : string }

val run : t -> folder:string -> environment:string array -> ?stable:string -> system:string -> Llm.message list -> run

val transcript : Llm.message list -> string

(** How a live process meets its session: a new one under an id TeaIDE chose, a session to resume, or a new session
    forked from [parent] at its message [at] (the last assistant message of the turn the fork goes through). *)
type session =
  | Opening of Native_session.Id.t
  | Resuming of Native_session.Id.t
  | Forking of { parent : Native_session.Id.t; at : string; session : Native_session.Id.t }

(** A chat's live process: [claude -p] reading stream-json user messages on stdin until stdin closes, writing
    stream-json with each message it takes echoed, its session kept by Claude Code, built-in tools off and TeaIDE's MCP
    server, the program and arguments [tools], its only tool, allowed without a prompt. The environment is [run]'s. *)
type live = { argv : string list; environment : string array; prefix : prefix }

val live : t -> folder:string -> environment:string array -> system:string -> tools:string * string list -> session -> live

(** One stream-json user message carrying these messages' text and images. *)
val said : Llm.message list -> Yojson.Safe.t
