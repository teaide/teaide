(** The reply of [claude -p --output-format stream-json --include-partial-messages --verbose], one JSON line at a time:
    the API's own events under [stream_event], whole [assistant] messages (their tool calls, and their text,
    which came as deltas already, as one message), and the final [result] with the session's usage. *)

(** The flags that make [claude -p] stream this way. *)
val flags : string list

val parsed : string -> Event.t list

(** The same of a line already read. *)
val events_of : Derived.Foreign.t -> Event.t list
