(** Where a new chat starts: on this core, or on the core of the project at a folder, where it moves before its first
    turn. New chat at the top starts in General; a project's own New chat starts in that project. *)

type t = Here | There of string

val of_new : general:string -> this:Project.t -> Protocol.new_chat_place -> t
