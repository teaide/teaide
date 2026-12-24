(** What reads the project's files for a search: ripgrep, run as this program, or the core's own scan, which leaves out
    files over 1 MB. *)

type t = Ripgrep of string | Scan

(** The [rg] shipped beside TeaIDE's program, else the one on the PATH, else the scan. *)
val found : unit -> t
