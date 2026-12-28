(** A room's code on one machine, in plain git: the room's branch, a lane per agent as a worktree on a branch of its
    own, a checkpoint as a commit with trailers, and a merge of a lane into the room's branch that moves the branch
    only by compare-and-swap. A merge git's lines cannot settle is tried definition by definition ([Definitions]);
    one that still conflicts moves nothing. *)

(** Why git did not do what was asked. *)
type error = Not_a_repository of string | Git_failed of { arguments : string list; code : int; output : string } | Git_missing of Git_program.error

val report : error -> string

type room

(** The room on its branch in the project's repository; the branch is made at [HEAD] when it is missing. *)
val room : project:string -> branch:string -> (room, [> `Lanes of error ]) result Lwt.t

(** A room on a branch of its own, made at [HEAD]: named as wanted, or with a number when the repository has it. *)
val opened : project:string -> wanted:string -> (room, [> `Lanes of error ]) result Lwt.t

val branch : room -> string
val head : room -> (string, [> `Lanes of error ]) result Lwt.t

type lane

(** The agent's lane: a worktree on [teaide/lane/<room>/<name>], made from the room's head when it is missing. *)
val lane : room -> name:string -> (lane, [> `Lanes of error ]) result Lwt.t

val folder : lane -> string
val lane_branch : lane -> string

(** A commit's author and committer (the owner of the agent that did the work) and their email, that agent (its
    [TeaIDE-Agent] trailer, and whom a merged definition is credited to), its first line, and its other trailers. *)
type signature = { author : string; email : string; agent : string; summary : string; trailers : (string * string) list; signing : signing }

(** How a checkpoint is signed. A brought agent's commits are its owner's, so only her device can sign them: that waits on a
    signing request up the room link, a constructor to come beside this one. *)
and signing = Unsigned  (** Plain git commits, as every checkpoint is today. *)

type committed = Committed of string | Unchanged

(** Commits everything changed in the lane, signed. *)
val committed : lane -> signature -> (committed, [> `Lanes of error ]) result Lwt.t

(** A file the lane changed since its last commit, and the lines added and removed. *)
type change = { path : string; added : int; removed : int }

val changes : lane -> (change list, [> `Lanes of error ]) result Lwt.t

(** What a commit changed against its first parent: files, and the definitions in those [Definitions] reads. *)
type touched = { files : string list; definitions : string list }

val touched : lane -> string -> (touched, [> `Lanes of error ]) result Lwt.t

(** A definition a merge took by name, and the author of the side it came from. *)
type definition = { name : string; author : string }

type merged =
  | Merged of { head : string; definitions : definition list; rebased : lane list }
      (** The room's new head, a merge commit whose parents are the old head and the lane's; the definitions each
          side changed in the files both changed, merged by definition; the [others] that moved up to it. *)
  | Conflicted of string list  (** The files git and the definitions could not settle; nothing moved. *)
  | Current  (** The room has all of the lane already. *)

(** Merges the lane into the room's branch, as [signature] says; then the lane, and each of [others] with no work
    of its own the room lacks, move up to the new head. *)
val merged : room -> lane -> others:lane list -> signature -> (merged, [> `Lanes of error ]) result Lwt.t

(** Moves a lane with no work of its own up to the room's head, when it lacks it: [Moved] to that head, or [Stayed]. *)
val caught_up : room -> lane -> ([ `Moved of string | `Stayed ], [> `Lanes of error ]) result Lwt.t

(** What git shows of a commit on the room's branch, as a person would ask it: commands, each followed by its output. *)
val shown : room -> string -> (string list, [> `Lanes of error ]) result Lwt.t
