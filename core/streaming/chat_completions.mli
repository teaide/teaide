(** An OpenAI-compatible endpoint's streamed chat completion ([stream: true]), one line of its server-sent events at a
    time: OpenAI, OpenRouter, vLLM, Ollama and the rest that serve [/chat/completions]. *)

(** What one chunk carries: the reply's text and reasoning, why it stopped, the tokens, or an error. *)
val events_of : Derived.Foreign.t -> Event.t list

(** One line of the stream: a [data:] line, or an error body the endpoint sent instead of a stream. [data: [DONE]],
    comments and blank lines carry nothing. *)
val parsed : string -> Event.t list
