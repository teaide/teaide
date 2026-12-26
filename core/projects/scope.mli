(** Where TeaIDE may look for and open projects on this computer (docs/home.md, Discovering a project). *)

type t =
  | Person of { home : string }  (** The person's own computer; [~] is their home folder. *)
  | Scratch of { roots : string list }
      (** A scratch run ([TEAIDE_PROJECT_SEARCH_ROOTS]): only inside these folders, never anywhere else; [~] is the first. *)

(** A folder inside a scope, by its real path; it may not exist yet. *)
type place

val of_environment : unit -> t
val read : home:string option -> roots:string option -> t

(** The real path a scope reaches for these words, [~] expanded; none outside a scratch run's roots or for a relative path. *)
val place : t -> string -> place option

val path : place -> string

(** Where a search starts when it names no folder: the home folder, or a scratch run's roots. *)
val starts : t -> place list

(** Roots the launcher has made eligible for an in-app approval. *)
val approvable : unit -> place list

(** The base scope plus roots approved during this core's session. *)
val discovery : unit -> t

val approve : place -> unit
val grants : unit -> place list

(** The path, when it is the parent folder or lies in it. *)
val inside : parent:string -> string -> string option

(** A folder inside one TeaIDE knows, or covered by an approval in this core session. *)
val permitted : known:string list -> place -> place option
