(** What an agent did, as one line of its chat: a file it read and its lines, a search and its matches, a command it
    ran with how it ended and the end of its output. Read from a tool call and its answer;
    anything else is not an action a chat shows. *)

(** The most bytes of a command's output a chat keeps: its last ones. *)
val kept : int

(** A command that ran: the agent's own words for it, its exit code, how long it took and the end of its output. *)
val ran : command:string -> why:string option -> code:int -> seconds:float -> output:string -> Protocol.chat_action

(** A command the person ended while it ran, [seconds] after it began. *)
val skipped : command:string -> why:string option -> seconds:float -> output:string -> Protocol.chat_action

(** A failed program's value, read back from its Elm text. *)
type failure = {
  label : string;  (** The constructors around the text it carries, else the text's first line. *)
  said : string;  (** That text with its real line breaks, its end as [ran] keeps. *)
}

val failure : string -> failure
val called : string -> (Value.t, Value.t) result -> Protocol.chat_action
val of_tool : Value.tool -> (Value.t, Value.t) result -> seconds:float -> Protocol.chat_action option
