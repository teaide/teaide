(** SHA-256 chains over cited journal lines, per record and per pack. *)

(** A journal event as cited: its [seq] and the SHA-256 of the exact line it was written as. *)
type link = { seq : int; digest : string }

val digest : string -> string
val link : Journal.t -> int -> link option

val record : change:string -> link list -> string

val pack : header:string -> string list -> string
