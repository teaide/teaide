(** The name of a shared Yjs document, as it appears in [/collab/<name>]. *)

type t =
  | Session  (** [session]: no content, it carries everyone's presence. *)
  | File of { path : Workspace.Path.t; version : string }
      (** [file:<path>@<sha256>]: one file as it was at that version on disk. *)

type refusal =
  | Unknown_name  (** Neither [session] nor [file:<path>@<sha256>]. *)
  | Bad_path of Workspace.Path.refusal  (** The path is not a file inside the project. *)

val parse : Workspace.t -> string -> (t, [> `Doc of refusal ]) result
val to_string : t -> string
val key : t -> string
