(** A text only this core could have signed, for as long as it runs. *)

type t

val of_text : string -> t
val to_string : t -> string

(** The text itself, when [key] is its signature. *)
val checked : string -> key:string -> string option
