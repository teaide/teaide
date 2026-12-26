(** The people channel [/collab/feed]: [/ws] frames for the people and comments of the log, and for conversations,
    whose turns and settings it carries with the author its token names. *)

type command =
  | Start of { target : Protocol.target; text : Threads.Text.t }
  | Reply of { thread : Protocol.comment_id; text : Threads.Text.t }
  | Resolve of Protocol.comment_id
  | Invite of { name : Person.Name.t; role : Protocol.team_role option; hours : int option; scope : Protocol.invite_scope option; audience : Protocol.invite_audience option }
  | Revoke of string  (** An invite's id. *)
  | Converse of Protocol.command  (** A conversation command, which the conversations' owner reads further. *)

(** The command as it came, and what the feed reads in it. *)
val parse : Workspace.t -> string -> (Protocol.command * command, Protocol.problem) result
val carried : Protocol.event -> Protocol.event option
val frame : Protocol.inbound -> string
