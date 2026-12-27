(** A pull request brought into a project by its own git: its commits under [refs/teaide/pull/], no branch touched. *)

type error =
  | Not_a_repository of string
  | Another_repository of { wanted : string; remotes : string list }
  | Git_failed of string

(** The remote a pull request comes from, its repository there, and its number. *)
type source = private { remote : string; repository : Pull_link.Repository.t; number : int }

val source : Project.t -> Pull_link.t -> (source, [> `Pull_checkout of error ]) result Lwt.t

(** Where the pull request's own changes begin, and its last commit. *)
type commits = { from : string; commit : string }

val fetched : Project.t -> source -> base_commit:string -> (commits, [> `Pull_checkout of error ]) result Lwt.t

(** Brings a worktree that stands at one of its commits to a later one; none when the worktree has gone another way. *)
val advanced : folder:string -> from:string -> into:string -> unit option Lwt.t

(** The lines of a file that take comments. *)
val places : Project.t -> commits -> string -> Pull_places.t Lwt.t

val explained : error -> string
