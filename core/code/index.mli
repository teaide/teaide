(** The outlines of a project's files, kept so that a refresh reads again only the files whose size, time or content
    changed since they were read. *)

type t

(** A file and its outline: none for a file in a language the map does not read, or over 1 MB. *)
type entry = { path : string; outline : Outline.t option }

val built : string -> t
val refreshed : t -> t
val root : t -> string

(** Sorted by path. *)
val entries : t -> entry list
