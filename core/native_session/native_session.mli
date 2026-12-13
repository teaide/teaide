(** A chat's session in a runtime that keeps its own sessions: Claude Code or Codex's app server. The chat journal
    names the session; the runtime holds what the model remembers. *)

(** A runtime that keeps sessions itself. *)
type runtime = Claude_code | Codex

(** A session's id in its runtime: the UUID Claude Code was started with, or the thread id Codex gave. *)
module Id : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string

  (** A random UUID (version 4), as [claude --session-id] takes. *)
  val fresh : unit -> t

  val equal : t -> t -> bool
end

(** Where a turn left a session: the runtime, the session, and the runtime's mark of the turn's last answer (Claude
    Code's last assistant message, Codex's turn), where a fork through that turn starts. *)
type place = { runtime : runtime; session : Id.t; mark : string }

(** How a chat's next turn meets its runtime. *)
type next =
  | Opening  (** No session yet, or another runtime's: start one, given the chat so far. *)
  | Continuing of place  (** Resume this session. *)
  | Branching of place  (** Fork from here: a new session that never takes this one's id. *)

type refusal = Same_session of Id.t  (** The runtime gave a fork its parent's id. *)

(** The next turn as this runtime meets it: a session of another runtime is no session of its. *)
val towards : runtime -> next -> next

(** A fork's new session, refused when it is the parent's. *)
val forked : parent:place -> Id.t -> (Id.t, [> `Native_session of refusal ]) result

(** A fresh id for a fork TeaIDE names itself (Claude Code's [--fork-session --session-id]): never the parent's. *)
val fresh_fork : parent:place -> Id.t

val runtime_to_string : runtime -> string
val runtime_of_string : string -> runtime option
val place_to_json : place -> (string * Yojson.Safe.t) list
val place_of_json : (string * Yojson.Safe.t) list -> place option
