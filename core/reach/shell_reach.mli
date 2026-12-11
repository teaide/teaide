(** What a shell script sent to the terminal can do, read from its text (docs/decisions.md, D111). It only reads when
    every command in it is one TeaIDE knows reads, every redirect writes to [/dev/null], a descriptor or a temp folder
    the script made with [mktemp] (and exits if it could not), and nothing in it is shell this reading does not
    follow. Anything else changes: unknown means change. This is the consent card's word; the sealed run is what
    enforces it. *)

(** The first thing in a script that this reading does not know only reads. *)
type change =
  | Writes_into of string  (** A redirect, [touch], [mkdir] or [tee] into this path. *)
  | Removes of string  (** [rm], [rmdir] or [unlink] of this path. *)
  | Moves of string  (** [cp], [mv], [ln] or [install] onto this path. *)
  | Temp_outside of string  (** [mktemp] with this template, outside [$TMPDIR]. *)
  | Git_writes of string  (** A git subcommand that writes, or git with no subcommand TeaIDE knows reads. *)
  | Sqlite_unchecked  (** [sqlite3] that may write: no [-readonly], another flag, a query that writes, or queries it cannot read. *)
  | Runs of string  (** A program TeaIDE does not know only reads, such as [_build/default/src/cli.exe]. *)
  | Unfollowed of string  (** Shell this reading does not follow, such as backquotes or an unquoted here-document. *)

type t = Reads | Changes of change

val of_script : string -> t

(** The change in words, after "it changes something:", such as "it runs _build/default/src/cli.exe". *)
val said : change -> string
