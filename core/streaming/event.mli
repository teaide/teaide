(** One thing a model's streamed reply carried, parsed at the boundary: from [claude -p --output-format stream-json] or
    from the Messages API's server-sent events. *)

type t =
  | Thinking of string  (** A piece of the model's thinking, as it arrives. *)
  | Text of string  (** A piece of the reply, as it arrives. *)
  | Message of string  (** The text received so far for a visible assistant message. *)
  | Tool of { name : string; input : Yojson.Safe.t }  (** A tool the model called, its input whole. *)
  | Usage of Llm.usage  (** The tokens one model call took so far, as the provider counts them. *)
  | Stopped of string  (** Why the model stopped: [end_turn], [max_tokens] and so on. *)
  | Refused of string  (** The model declined, in this category. *)
  | Result of { text : string; usage : Llm.usage }  (** [claude -p]'s answer, with the tokens of every call it made. *)
  | Failed of { code : string; message : string }  (** The provider reported an error: its kind and its words. *)
  | Other of Yojson.Safe.t  (** Anything else the stream carried, kept whole. *)
  | Unreadable of string  (** A line that is not JSON. *)

val usage_of_json : Yojson.Safe.t -> Llm.usage
