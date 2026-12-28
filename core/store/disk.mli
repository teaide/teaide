(** Folders and files the store writes under the person's TeaIDE folder. *)

(** Makes a folder and the folders above it that are missing. *)
val folder : string -> unit

(** Replaces a file's text by renaming a sibling into place, making its folder first. *)
val replaced : string -> string -> unit

val read : string -> string option

(** Removes a folder with everything in it. *)
val removed : string -> unit

(** Runs work while no other process holds the lock file; work that asks for the same lock would lose it. *)
val alone : string -> (unit -> 'a) -> 'a

(** The total size of the regular files under a folder; 0 when there is none. *)
val size : string -> int
