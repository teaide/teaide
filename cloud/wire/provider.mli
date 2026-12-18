(** A company whose account a person signs in to TeaIDE with. *)

type t = Github | Google | Microsoft | Apple

val all : t list
val to_string : t -> string
val of_string : string -> t option

val label : t -> string
