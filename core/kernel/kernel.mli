(** What the core does with the human's commands, before any agent is involved. *)

val handle :
  Log.t ->
  Workspace.t ->
  session:Protocol.session_id ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  Protocol.command ->
  unit Lwt.t
