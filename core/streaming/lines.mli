(** Bytes as they arrive, cut into whole lines; a line may come in any number of chunks. *)

type t

val empty : t

(** The whole lines this chunk completes, without their end ([\n] or [\r\n]), and what waits for the rest. *)
val fed : t -> string -> string list * t

(** The last line, when the bytes ended without a line end. *)
val rest : t -> string option
