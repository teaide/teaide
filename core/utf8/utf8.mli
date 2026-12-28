(** Text made of a program's raw bytes. *)

(** The bytes as valid UTF-8, each broken character replaced. *)
val of_raw : string -> string

(** At most the first bytes, ending on a whole character. *)
val first : bytes:int -> string -> string
