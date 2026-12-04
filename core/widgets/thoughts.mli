(** The model turns agents are in the middle of, as the model streams them: what it thought and wrote so far and
    since when. The [thinking] source reads them; the log keeps only each finished turn's thinking ([agent.thought]). *)

type t

val create : unit -> t
val heard : t -> Protocol.agent_id -> Servers.Meter.heard -> unit

(** Each turn in progress as [{agent, thinking, said, since}], the newest end of long text kept. *)
val to_json : t -> Yojson.Safe.t

(** Resolves once a turn moved on since the last time it resolved, at most about twelve times a second. *)
val changed : t -> unit Lwt.t
