(** A chat's live Claude Code process over its wire ([Claude.live]): a turn writes one stream-json user message and
    reads until a [result] after which every message written is taken. A message written while the turn runs (a
    queued message) goes to the same stdin; Claude Code takes it into the turn or as a turn of its own right after,
    and the TeaIDE turn lasts until it is answered. *)

type t

(** A finished turn: the reply (every result's text, their usage summed), the session it ran in, the mark of its last
    assistant message, and the dollars Claude Code estimated for it, when it said. *)
type turned = { reply : Streaming.Reply.t; session : string; mark : string; cost : float option }

val opened : Wire.t -> t

(** One turn, one at a time per process. Cancelling it ends the process; the next turn resumes the session. A call of the
    person's own servers that only reads, as the server says, runs at once; any other waits for the answer. *)
val turn :
  ?servers:Own_server.reach ->
  ?own:Own_tools.reach ->
  t -> Llm.message list -> heard:(Streaming.Event.t -> unit) -> control:((string -> (unit, string) result Lwt.t) option -> unit) -> (turned, Problem.t) result Lwt.t

val live : t -> [ `Live | `Closed ]
val closed : t -> unit Lwt.t
