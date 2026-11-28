(** The project directory the core works in, and the only files it may touch. *)

type t

(** A path that was checked to stay inside the project. *)
module Path : sig
  type project := t
  type t

  type refusal =
    | Outside  (** Absolute, with [..], resolving outside the project, or into its private state ([.git], [.teaide/] but its settings). *)
    | Missing  (** No regular file there. *)

  val parse : project -> string -> (t, [> `Path of refusal ]) result
  val relative : t -> string
end

type reading =
  | Text of { text : string; version : string }
  | Binary  (** Not valid UTF-8. *)
  | Too_large of int  (** Size in bytes, over the limit. *)

val at : string -> t
val list : t -> query:string -> string list
val read : Path.t -> reading
val write : Path.t -> string -> unit
val version : string -> string
val reveal : Path.t -> unit
