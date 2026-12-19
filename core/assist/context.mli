(** What the person points a goal or a question at: files, lines, a selection, a symbol, a terminal, a commit, a
    diff, a problem, a page, a tool's result or an earlier goal. The core reads each one to text, capped, and the
    planner and every part get it with where it came from. *)

type item = private
  | File of { path : string }  (** A file, or a folder's entries. *)
  | Lines of { path : string; first : int; last : int }
  | Selection of { path : string; first : int; last : int; text : string }  (** As the editor holds it, saved or not. *)
  | Symbol of { name : string; path : string; line : int }
  | Terminal of { terminal : string }  (** What a terminal session shows. *)
  | Output of { terminal : string; text : string }  (** Output the person selected in a terminal. *)
  | Commit of { hash : string }
  | Diff of { path : string }  (** A file's working changes against the last commit. *)
  | Problem of { path : string; line : int; message : string }
  | Url of { url : Capability.Url.t }
  | Tool of { integration : string; tool : string; arguments : Yojson.Safe.t }  (** A reading tool's answer. *)
  | Goal of { goal : Protocol.goal_id }
  | Conversation of { conversation : Protocol.conversation_id }  (** An Ask conversation's turns. *)
  | Attachment of { file : string; name : string; media : string; item : Protocol.waiting_item option }
      (** A file attached to the message, as the chat keeps it; [item] when it is something waiting for the person. *)

(** Why the context of a goal could not be read; [index] is the item's place in the list. *)
type error =
  | Malformed of { index : int; report : string }
  | Outside of { index : int; path : string }
  | Unreadable of { index : int; path : string }
  | Beyond of { index : int; path : string; lines : int }  (** The file has only [lines] lines. *)
  | Refused of { index : int; integration : string; tool : string; report : string }
  | Changes of { index : int; integration : string; tool : string }  (** A tool that changes something is no context. *)
  | Unfetched of { index : int; url : string; report : string }
  | Unknown_goal of { index : int; goal : string }
  | Unknown_conversation of { index : int; conversation : string }

(** An item read to text, and how much of it fit. *)
type resolved = private { item : item; text : string; fit : Protocol.fit }

val item_cap : int
val total_cap : int
val parse : Yojson.Safe.t -> (item list, [> `Context of error ]) result
val resolve :
  project:string ->
  hub:Integration.Hub.t ->
  recall:(Protocol.conversation_id -> string option) ->
  Log.t ->
  item list ->
  (resolved list, [> `Context of error ]) result Lwt.t
val capped : (item * string) list -> resolved list
val paths : resolved list -> string list
val prompt : resolved list -> string
val to_protocol : resolved -> Protocol.context_item

val attachments : Protocol.context_item list -> Protocol.chat_attachment list
val json_of_error : error -> Yojson.Safe.t
