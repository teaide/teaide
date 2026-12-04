(** [claude -p] as TeaIDE runs it: apart from the person's own Claude Code. TeaIDE's prompt replaces Claude Code's,
    and nothing of the person's setup loads (settings, CLAUDE.md, auto-memory, skills, commands, hooks, plugins, MCP
    servers, built-in tools), whatever arguments the project's model.json gives. *)

type t

(** The program, and of the arguments model.json gives it only those that choose the model: [--model],
    [--fallback-model] and [--effort], as [--flag value] or [--flag=value]; an empty value, or one that starts with [-], is
    none. *)
val of_args : program:string -> string list -> t

val named : t -> string -> t
val model : t -> string option
val program : t -> string

(** What a person reads of the command: the program and the arguments it keeps. *)
val shown : t -> string list

(** The system prompt of a run, and the file it is read from: named by its digest, so the same text is the same file. *)
type prefix = { file : string; text : string }

(** One run: the whole command line from the program on, its environment, the system prompt it reads, and its stdin. *)
type run = { argv : string list; environment : string array; prefix : prefix; input : string }

(** The system prompt is [stable] when there is one, else [system], so it stays byte for byte the same across the turns
    of a conversation and the API caches it; the rest of [system] and the conversation go on stdin. [folder] holds the
    prompt files. *)
val run : t -> folder:string -> environment:string array -> ?stable:string -> system:string -> Llm.message list -> run

(** A conversation as one text: the only message as it is, or every message under the heading of who said it. *)
val transcript : Llm.message list -> string
