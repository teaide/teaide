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

(** An agent's changes written straight into a chat's checkout, and a file of them put back as it was. *)
module Landed : sig
  (** The checkout's applied diffs as the log tells them, with the person's rulings. *)
  type t

  (** What ruling one file does on disk: nothing, or the file put back as it was before the chat's change, which rules
      the later undecided changes of the same file too. *)
  type step = Kept | Restored of { checkout : string; change : Tools.change; diffs : Protocol.diff_id list }

  (** Writes the project's changes into [checkout] over what it holds now, merged where the person changed a file too;
      all or nothing. The changes as the checkout took them, or why none were written. *)
  val written : checkout:string -> Tools.change list -> (Tools.change list, string) result Lwt.t

  val files : Tools.change list -> Protocol.applied_file list
  val of_events : Protocol.event list -> t

  (** Refused for a diff never applied, a file it does not show or already ruled, and a discard under a later kept change. *)
  val ruled :
    Protocol.diff_id -> file:string -> Protocol.file_ruling -> t -> (step, [ `Not_applied | `Unknown | `Decided | `Kept_later ]) result

  (** Refused, writing nothing, when the file changed on disk since. *)
  val carried : step -> (unit, [ `Moved ]) result Lwt.t
end
