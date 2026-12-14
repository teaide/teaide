(** A call in plain words, for the card that asks the person (docs/mcp.md): what it does, from the call and the
    schema's [about] line, and its arguments as the details behind a disclosure. *)

(** What a protocol command does, as the verb phrase a card puts after "asks:": "ask Asya’s Codex: “…”", "invite Asya
    to this chat as Builder for 72 hours". [agent] names an agent of a chat by the key or name a call gives it. *)
val command : agent:(Protocol.conversation_id option -> string -> string) -> Protocol.command -> string

(** A hub tool's call in plain words: the first clause of its [about], speaking to the person, and up to three of its short
    arguments. *)
val tool : about:string -> Yojson.Safe.t -> string

(** The arguments, one "key: value" line each, nothing left out and nothing as JSON. *)
val details : Yojson.Safe.t -> string
