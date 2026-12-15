(** The Messages API's streamed reply ([stream: true]), one line of its server-sent events at a time. *)

(** What one event of the Messages API stream carries: [content_block_delta], [message_start], [message_delta],
    [error] and the rest. *)
val events_of : Derived.Foreign.t -> Event.t list

(** One line of the event stream: a [data:] line, or an error body the API sent instead of a stream. [event:] lines,
    comments and blank lines carry nothing of their own. *)
val parsed : string -> Event.t list
