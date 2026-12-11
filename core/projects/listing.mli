(** Each project's chat list as its core last wrote it, one file a project, for a window across projects. *)

type error = Unwritable of { path : string; report : string }

val write : home:string -> Protocol.chat_project -> Protocol.chat_row list -> (unit, [> `Listing of error ]) result
val read : home:string -> (Protocol.chat_project * Protocol.chat_row list) list
