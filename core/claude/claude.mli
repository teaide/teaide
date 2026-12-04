(** [claude -p] as TeaIDE runs it, with TeaIDE's prompt and nothing of the person's Claude Code setup. *)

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
