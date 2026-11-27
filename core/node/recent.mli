(** The projects the home lists: each folder with the branch it is on and when TeaIDE last worked in it, most recent first. *)

(** What the folder's checkout is on. *)
type branch =
  | On of string  (** A branch, by name. *)
  | Detached of string  (** A commit, by its short hash. *)
  | Unborn of string  (** A repository with no commit yet, on the branch its first commit will make. *)
  | No_repository

(** When TeaIDE last wrote the project's log. *)
type activity = Never | Last of float  (** Seconds since the epoch. *)

type t = private { path : string; name : string; branch : branch; activity : activity }

val make : path:string -> branch:branch -> activity:activity -> t

(** Reads a folder: its [.git] (a folder, or a file naming the linked worktree's) and the mtime of [.teaide/log/events.jsonl]. *)
val read : string -> t

(** Most recently active first, then folders never opened by TeaIDE; ties by path. The result does not depend on the order of the input. *)
val order : t list -> t list

val branch_to_json : branch -> Yojson.Safe.t
