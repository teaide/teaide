(** The people channel, [/collab/feed]: the same frames as [/ws], for the collaboration part of the log.
    Out: a [person.admitted] reply first, then every [person.invited], [comment.added] and [thread.resolved]
    event, an [invite.minted] reply per invite, and a [problem] reply per refused command.
    In: [comment.on_file], [comment.on_widget], [comment.on_node], [comment.reply], [thread.resolve] and
    [person.invite]. *)

type command =
  | Start of { target : Protocol.target; text : Threads.Text.t }
  | Reply of { thread : Protocol.comment_id; text : Threads.Text.t }
  | Resolve of Protocol.comment_id
  | Invite of Person.Name.t

val parse : Workspace.t -> string -> (command, Protocol.problem) result
val carried : Protocol.event -> Protocol.event option
val frame : Protocol.inbound -> string
