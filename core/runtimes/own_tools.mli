(** The tools a runtime brings itself, its shell and its file edits, as a chat's turn uses them: under the runtime's own
    sandbox, with every step out of the project held for the person. *)

(** What a runtime asks before its own tool goes on. *)
type ask =
  | Command of { line : string; why : string option }  (** A command its sandbox does not cover. *)
  | Reading of string  (** A path outside the project, or a closed one. *)
  | Writing of string list  (** The paths an edit changes. *)
  | Reaching of string  (** The host a command wants on the network. *)
  | Page of string  (** The address of a web page. *)
  | Words of string  (** What it searches the web for. *)
  | Another of { tool : string; given : string option }

(** A runtime new enough to keep the closed paths closed to its own commands. *)
type fit

val fit : Native_session.runtime -> version:string -> fit option

type reach =
  | Shut  (** The runtime's own tools are off. *)
  | Open of {
      fit : fit;
      secret : string list;  (** Paths a command cannot read, and a read of which is asked about. *)
      fixed : string list;  (** Paths a command cannot change. *)
      asked : ask -> Own_server.answer Lwt.t;
    }

(** What TeaIDE asks when Claude Code wants this tool; none when the call lacks what the tool takes. *)
val of_claude : string -> Derived.Foreign.t option -> ask option

(** The script inside a command line that hands it to a shell, such as [ls] in [/bin/zsh -lc ls]; any other line as it is. *)
val script : string -> string

(** A call Claude Code made of a tool of its own. *)
type call

val called : string -> Derived.Foreign.t option -> call option

(** What the finished call did, as the chat shows it, then whether it may have changed files. *)
val ended : call -> seconds:float -> said:string -> detail:Derived.Foreign.t option -> Streaming.Event.t list
