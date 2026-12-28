(** The chats whose runtime runs now: one process per live chat (Codex's app server, or Claude Code), kept between its
    turns and stopped once the chat has been idle for a while. The next turn after a stop starts a process again and
    resumes the chat's session. *)

(** When a chat's process stops: never while a turn runs, and once it has been idle for [idle] seconds. *)
module Idle : sig
  type t

  (** What happens to a chat's process: a turn begins or ends at a time, or the clock is looked at. *)
  type event = Began | Ended of float | Checked of float

  type verdict = Keep | Stop

  (** A process that has just started, before its first turn. *)
  val started : float -> t

  val step : idle:float -> t -> event -> t * verdict
end

(** A process a chat's turns run in. *)
type process = Codex of Codex_server.t | Claude of Claude_live.t

(** What a turn needs of the chat's process: the runtime, everything the process was started with (a process started
    otherwise is stopped, not reused), and the session it must already hold, if any. *)
type wanted = { runtime : Native_session.runtime; started_with : string; session : Native_session.Id.t option }

type t

val create : idle:float -> t

(** Runs [turn] in the chat's process, starting one with [start] (which gives the process and what stops what started
    with it) when none fits; [turn] gives its result and the session the process now holds. *)
val using :
  t ->
  chat:string ->
  wanted ->
  start:(unit -> (process * (unit -> unit Lwt.t), 'e) result Lwt.t) ->
  (process -> ('a * Native_session.Id.t, 'e) result Lwt.t) ->
  ('a, 'e) result Lwt.t

(** The chats with a process running, for tests and the activity monitor. *)
val running : t -> string list

(** Stops the chat's process, also one that is only starting; there is none once this returns. *)
val ended : t -> chat:string -> unit Lwt.t
