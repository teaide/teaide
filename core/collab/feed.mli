(** The people channel [/collab/feed]: [/ws] frames for the people and comments of the log. *)

type command =
  | Start of { target : Protocol.target; text : Threads.Text.t }
  | Reply of { thread : Protocol.comment_id; text : Threads.Text.t }
  | Resolve of Protocol.comment_id
  | Invite of Person.Name.t

val parse : Workspace.t -> string -> (command, Protocol.problem) result
val carried : Protocol.event -> Protocol.event option
val frame : Protocol.inbound -> string
