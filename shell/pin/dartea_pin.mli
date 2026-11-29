(** The Dartea compiler the shell is built with: the commit or the version [shell/dartea.pin] names, checked against
    the compiler [$DARTEA] names (docs/dev.md, "The pinned Dartea"). *)

(** A git commit: 7 to 40 hex digits, kept in lower case. *)
module Commit : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

type t = private Commit of Commit.t | Version of string  (** A version as [dartea --version] prints it. *)

(** What a git checkout's build of the compiler is: the checkout's HEAD, the tracked sources of the compiler changed
    since that commit, and those written after the binary. *)
type checkout = { head : string; changed : string list; newer : string list }

(** Why the build may not use the compiler. *)
type error =
  | Malformed of string  (** The pin's text names no single commit or version. *)
  | Unset of t  (** [$DARTEA] is not set. *)
  | Missing of { pin : t; path : string }  (** [$DARTEA] is not the absolute path of an executable file. *)
  | Untracked of { pinned : Commit.t; path : string }  (** The compiler is not built inside a git checkout. *)
  | Elsewhere of { pinned : Commit.t; path : string; head : string }  (** Its checkout is at another commit. *)
  | Uncommitted of { pinned : Commit.t; path : string; files : string list }  (** Its sources changed since the commit. *)
  | Stale of { pinned : Commit.t; path : string; files : string list }  (** Its sources are newer than the binary. *)
  | Other_version of { pinned : string; path : string; found : string }  (** It reports another version. *)

(** A compiler that is the pinned one, and the path it was found at. *)
module Verified : sig
  type t

  val path : t -> string
  val stamp : t -> digest:string -> string
end

val of_string : string -> (t, [> `Pin of error ]) result
val to_string : t -> string
val compiler : t -> string option -> (string, [> `Pin of error ]) result
val checked_out : Commit.t -> path:string -> checkout option -> (Verified.t, [> `Pin of error ]) result
val reported : string -> path:string -> string -> (Verified.t, [> `Pin of error ]) result
val message : error -> string
