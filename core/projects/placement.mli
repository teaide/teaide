(** Where a new chat starts: on this core, or on the core of the project at a folder. *)

type t = Here | There of string

val of_new : general:string -> this:Project.t -> Protocol.new_chat_place -> t
