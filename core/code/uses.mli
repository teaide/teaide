(** How often a project's files use names as whole words, counted when asked and kept nowhere; files over 1 MB are not
    counted. *)

(** How many times the files of the folder have each of the names, its definitions included. *)
val counted : Engine.t -> root:string -> string list -> string -> int
