(** Where a project's files are checked out: its main folder or a linked worktree, and what is checked out there. *)

(** What is checked out. *)
type head =
  | Branch of string  (** A branch, by its short name. *)
  | Detached of string  (** A commit, by its full hash. *)
  | Unversioned  (** A folder without git. *)

type kind = Main_folder | Worktree

type t = private { path : string; head : head; kind : kind }

(** Why git's porcelain listing was not read. *)
type error = Malformed of string  (** A block that is not what [git worktree list --porcelain] writes. *)

val of_porcelain : string -> (t list, [> `Checkout of error ]) result
val unversioned : string -> t

(** The folders, relative to this one, that hold its other checkouts, when they lie inside it. *)
val nested : within:string -> t list -> string list

val listed : string -> (t list, [> `Checkout of error | `Git of string ]) result Lwt.t

(** The checkout a path is in: the innermost one, as a worktree may lie inside the main folder. *)
(** The checkouts a person means by this word: their folder's name or the end of its path, their branch, or the branch's last part. *)
val called : string -> Protocol.checkout list -> Protocol.checkout list

val holding : string -> t list -> t option

val to_protocol : t -> Protocol.checkout_owner -> Protocol.checkout
