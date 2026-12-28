(** A ustar archive of regular files, written one way only: entries in the order given, mode 0644 or 0755, owner 0,
    time 0, no user or group names, the end marked by two zero blocks and nothing after. [read] takes only such an
    archive, so one archive has exactly one byte form. *)

(** Whether a file may be run. *)
type mode = Plain | Executable

type entry = { path : string; mode : mode; contents : string }

(** Why bytes are not an archive of this form. *)
type error =
  | Truncated
  | Path_too_long of string  (** More than 100 bytes, which a ustar name field does not hold. *)
  | Misplaced of string  (** A path that is not of names from the archive's own folder down, such as one with [..]. *)
  | Bad_header of string  (** A header that is not ustar, a regular file, or whose checksum is wrong. *)
  | Not_canonical  (** An archive, but not as [write] makes it. *)

val write : entry list -> (string, [> `Tarball of error ]) result
val read : string -> (entry list, [> `Tarball of error ]) result
