(** The program a runtime runs as, where this machine has it. *)

type t

val of_program : string -> t option
val path : t -> string

(** What the program answers for its version, such as [2.1.356]; asked once for each file, until the file changes. *)
val version : t -> string option Lwt.t
