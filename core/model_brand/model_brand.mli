(** A provider reached with an API key at its own OpenAI-compatible address: where it answers, and the variable its key
    is also read from. *)

val base_url : Protocol.model_brand -> string
val variable : Protocol.model_brand -> string
