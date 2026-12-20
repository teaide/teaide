(** A git worktree on a branch of its own: one for a goal, one for each of its agents, under
    [.teaide/worktrees/] in the project. [excluded] keeps [.teaide/] out of git, except [.teaide/threads/] (the shared
    conversations), in the repository's [info/exclude]. *)

type t

(** Why git did not do what was asked. *)
type error =
  | Not_a_repository of string  (** The project is not inside a git repository. *)
  | Git_failed of { arguments : string list; code : int; output : string }
  | Git_missing of Git_program.error  (** git is not on this machine. *)

(** How merging an agent's branch into the goal's went. *)
type merged =
  | Merged of string  (** The commit on the goal branch. *)
  | Conflicted of string list  (** The files both sides changed; the merge was aborted. *)

val excluded : project:string -> unit Lwt.t

(** What a goal's branch starts from: the [HEAD] of the project's folder, or a branch or commit. *)
type base = Head | At of string

val opened : project:string -> base:base -> name:string -> (t, [> `Worktree of error ]) result Lwt.t
val branched : t -> name:string -> (t, [> `Worktree of error ]) result Lwt.t

val reopened : project:string -> name:string -> (t, [> `Worktree of error ]) result Lwt.t
val directory : t -> string
val branch : t -> string
val committed : t -> message:string -> (unit, [> `Worktree of error ]) result Lwt.t
val merged : into:t -> t -> (merged, [> `Worktree of error ]) result Lwt.t
val resolved : into:t -> t -> Protocol.side -> (string, [> `Worktree of error ]) result Lwt.t
val rewound : t -> before:string -> (unit, [> `Worktree of error ]) result Lwt.t

val removed : t -> (unit, [> `Worktree of error ]) result Lwt.t
val report : error -> string
