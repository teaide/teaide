(** Who a checkout belongs to, and when TeaIDE may remove a worktree it made: never the person's. *)

(** A branch name git accepts for a new branch. *)
module Branch : sig
  type t

  val of_string : string -> (t, [> `Branch of string ]) result
  val to_string : t -> string
end

(** A worktree TeaIDE made for one chat: its folder and branch, the base it branched from, and its project's key. *)
type made = private { path : string; branch : string; base : string; project : string; chat : Protocol.session_ref }

type owner = Persons | Made_for of made

(** Where the chat's work in the worktree stands. *)
type work = Open | Merged | Discarded

type changes = Clean | Uncommitted of int  (** The number of changed or untracked files. *)

(** Why a worktree stays. *)
type kept = Persons_worktree | Work_open | Has_changes of int

(** A worktree that may go: only [verdict] makes one. *)
type removable

type verdict = Remove of removable | Keep of kept

val verdict : owner -> work -> changes -> verdict
val removing : removable -> made
val make : home:string -> Project.t -> chat:Protocol.session_ref -> base:string -> Branch.t -> (made, [> `Git of string ]) result Lwt.t
val default_base : Project.t -> (string, [> `Git of string ]) result Lwt.t
val named : Project.t -> string -> Branch.t Lwt.t
val changes : string -> (changes, [> `Git of string ]) result Lwt.t
val work : made -> [ `Discarded | `Claimed_merged ] -> work Lwt.t
val remove : removable -> (made, [> `Git of string ]) result Lwt.t
val asked_away : Project.t -> owner -> string -> (unit, [> `Git of string ]) result Lwt.t
val owner_to_protocol : owner -> Protocol.checkout_owner
val made_to_json : made -> Yojson.Safe.t
val made_of_json : Yojson.Safe.t -> made option
