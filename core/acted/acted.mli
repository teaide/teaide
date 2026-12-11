(** What an agent did, as one line of its chat: a file it read and its lines, a search and its matches, a command it
    ran with how it ended and the end of its output. Read from a tool call and its answer, or from a finished item of a
    Codex turn; anything else is not an action a chat shows. *)

(** The most bytes of a command's output a chat keeps: its last ones. *)
val kept : int

val of_tool : Value.tool -> (Value.t, Value.t) result -> seconds:float -> Protocol.chat_action option
val of_codex : Yojson.Safe.t -> Protocol.chat_action option
