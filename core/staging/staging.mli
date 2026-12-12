(** An agent's changes as a staged diff carries them: text the person reads, and only a typed note for a binary or
    too large file, never its bytes. *)

(** The hunks of a diff, each side valid UTF-8 without NUL and at most [side] bytes, at most [total] bytes together,
    and the files left out of them. *)
type t = private { hunks : Protocol.hunk list; unshown : Protocol.unshown_file list }

(** The [+] and [-] lines of a hunk's unified diff. *)
type counts = { added : int; removed : int }

val side : int
val total : int
val of_changes : Tools.change list -> t
val counted : Protocol.hunk -> counts

(** The changes git would track in [root]: a project path that [.gitignore] or the excludes cover and that git does
    not already track is left out. Outside a repository every change is kept. *)
val trackable : root:string -> Tools.change list -> Tools.change list Lwt.t

(** The person's rulings on one staged diff, file by file: it settles once every shown file is ruled, accepted when
    any file is (the discarded ones left out), rejected when every one is discarded. Accepting, rejecting or returning
    the whole diff rules every file still open. *)
module Verdicts : sig
  type t

  (** A diff's shown files, none ruled yet. *)
  val staged : Protocol.hunk list -> t

  (** Rules one file: refused for a file the diff does not show, or one already ruled. *)
  val rule : file:string -> Protocol.file_ruling -> t -> (t, [ `Unknown | `Decided ]) result

  (** Rules every file still open the same way, as ruling the whole diff does. *)
  val settle : Protocol.file_ruling -> t -> t

  (** What the rulings so far settle. *)
  type outcome = Pending | Accepted of { discarded : string list } | Rejected

  val outcome : t -> outcome

  (** The diff's rulings as the log tells them, or none when it never staged. *)
  val of_events : Protocol.diff_id -> Protocol.event list -> t option

  (** Each shown file of the diff, with what it changes and how it stands. *)
  val changes : Protocol.diff_id -> t -> Protocol.chat_change list
end
