(** The programs people read text and look for files with, which can also write: which calls of them surely do not. *)

type t [@@deriving of_json]

(** What a call shows: the text of files, facts about files and folders, or neither. *)
type 'word look = Contents of 'word list | Facts of 'word list | Nothing

(** What a call with these arguments shows, each beside its text; none when it may write, or may start another program. *)
val looks : t -> (string * 'word) list -> 'word look option
