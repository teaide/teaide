(** One thing a model's streamed reply carried, parsed at the boundary: from [claude -p --output-format stream-json] or
    from the Messages API's server-sent events. *)

(** A command the runtime runs now: its own name for the call, and the process of the runtime, when there is one. *)
type running = { key : string; line : string; why : string option;  (** The agent's own words for it. *) runtime : int option }

type native_activity = Running_command of running | Calling_integration of string option | Searching_web

(** A finished step of a tool the runtime brings itself. *)
type own_step =
  | File_read of { path : string; lines : int option }
  | Command_ran of { key : string; line : string; why : string option; code : int; seconds : float; output : string }
  | Page_read of { url : string; output : string }
  | Web_searched of { query : string; results : int; output : string }

type t =
  | Thinking of string  (** A piece of the model's thinking, as it arrives. *)
  | Text of string  (** A piece of the reply, as it arrives. *)
  | Message of { item : string option; text : string }  (** The text received so far for a visible assistant message. *)
  | Composing of string  (** The model began to write a call of this tool. *)
  | Tool of { name : string; input : Derived.Foreign.t }  (** A tool the model called, its input whole. *)
  | Own_server of { server : string; tool : string; outcome : (string, string) result }
      (** A finished call of an MCP server the person set up for the runtime itself, and what it said. *)
  | Own_tool of own_step
  | Files_touched  (** A command or an edit of the runtime's own ended: files of the checkout may have changed. *)
  | Native_activity of native_activity list  (** All that runs now, the latest begun last; none while the model is awaited. *)
  | Command_said of { key : string; more : string }  (** More of a running command's output. *)
  | Usage of Llm.usage  (** The tokens one model call took so far, as the provider counts them. *)
  | Stopped of string  (** Why the model stopped: [end_turn], [max_tokens] and so on. *)
  | Refused of string  (** The model declined, in this category. *)
  | Result of { text : string; usage : Llm.usage }  (** [claude -p]'s answer, with the tokens of every call it made. *)
  | Failed of Failure.t  (** The provider reported an error, read as a failure. *)
  | Other of Derived.Foreign.t  (** Anything else the stream carried, kept whole. *)
  | Unreadable of string  (** A line that is not JSON. *)

(** The tokens as the Messages API and Claude Code count them, and what an error says of itself. *)

type counts = { input_tokens : int option; output_tokens : int option; cache_read_input_tokens : int option; cache_creation_input_tokens : int option }
type kind = Overloaded_error
type fault = { type_ : kind option; message : string option }

val counts_of_json : Yojson.Basic.t -> counts
val fault_of_json : Yojson.Basic.t -> fault
val usage : counts -> Llm.usage
