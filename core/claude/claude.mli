(** [claude -p] as TeaIDE runs it, with TeaIDE's prompt: a single turn for a model TeaIDE's loop drives, with nothing of
    the person's Claude Code setup, or a chat's live process with its own session, the person's CLAUDE.md files and
    skills, their MCP servers where a chat takes them, and none of their hooks or built-in tools. *)

type t

val of_args : program:string -> string list -> t

val named : t -> string -> t

(** The same Claude Code with these skills of the person's turned off in its live process. *)
val without_skills : t -> string list -> t

(** The skills [without_skills] turned off. *)
val off : t -> string list

val model : t -> string option
val program : t -> string

val shown : t -> string list

(** The words of every run's command line, its system prompt file named as such: what trusting the folder lets run. *)
val command : t -> string list

(** A run's system prompt and its file, named by the text's digest. *)
type prefix = { file : string; text : string }

(** One run: command line, environment, system prompt and stdin. The environment holds only the path, home and user,
    the temporary folder, the locale, Claude Code's login and endpoint and the proxy from the core's, and the two
    switches that keep the person's CLAUDE.md and memory out; [--safe-mode] keeps the rest of their setup out. *)
type run = { argv : string list; environment : string array; prefix : prefix; input : string }

(** A bare run of TeaIDE's own helper on the person's Claude Code, which only a development build may make. *)
val run : t -> development:Build.development -> folder:string -> environment:string array -> ?stable:string -> system:string -> Llm.message list -> run

(** The command line and environment of a process that only tells what it offers: no hooks, servers or tools, no session kept. *)
val telling : environment:string array -> string list * string array

val transcript : Llm.message list -> string

(** How a live process meets its session: a new one under an id TeaIDE chose, a session to resume, or a new session
    forked from [parent] at its message [at] (the last assistant message of the turn the fork goes through). *)
type session =
  | Opening of Native_session.Id.t
  | Resuming of Native_session.Id.t
  | Forking of { parent : Native_session.Id.t; at : string; session : Native_session.Id.t }

(** What a repository's own files ask Claude Code to start. *)
module Repository : sig
  (** The MCP servers of the [.mcp.json] files from this folder up to its git root, each with the line it runs. *)
  val servers : string -> (string * string) list
end

(** Whose settings files count: the person's own alone, or the folder's too. *)
type sources = Persons_own | Folders_too

(** The MCP servers a live process starts: TeaIDE's alone, the person's and the folder's too, or the person's without
    these of a folder they do not trust, whose settings then allow no call either. *)
type servers = Ours_only | Theirs | Theirs_barring of string list

(** The tools of Claude Code's own a live process has beside TeaIDE's. *)
type hands =
  | Skills_only
  | Its_own of { secret : string list; fixed : string list }
      (** Its shell, in its own sandbox, its file edits and its web, each step out of the project asked about on stdout; commands
          cannot read [secret] nor change [fixed]. *)

(** A chat's live process: [claude -p] reading stream-json user messages on stdin until stdin closes, writing
    stream-json with each message it takes echoed, its session kept by Claude Code. It loads the person's user, project
    and local settings, so their CLAUDE.md files and skills apply, minus the skills [off] names; their hooks, the shell
    lines in skills and, unless [servers] says otherwise, every MCP server of theirs stay off. With their servers it
    asks on stdout before a call their rules don't allow, and may read the environment they rely on. Its tools are [Skill], which only loads a skill's text, those [hands] gives it, and
    TeaIDE's MCP server, the program and arguments [tools], allowed without a prompt. The environment is [run]'s
    without the switch that keeps CLAUDE.md out, and with the one that drops the skills Claude Code bundles. *)
type live = { argv : string list; environment : string array; prefix : prefix }

val live : t -> folder:string -> settings:sources -> environment:string array -> system:string -> servers:servers -> hands:hands -> tools:string * string list -> session -> live

(** The name TeaIDE lists a tool under, of the name Claude Code gives it. *)
val own_tool : string -> string

(** One stream-json user message carrying these messages' text and images. *)
val said : Llm.message list -> Yojson.Basic.t
