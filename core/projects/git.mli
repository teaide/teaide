(** git in a folder, never asking for a password. *)

val run : string -> string list -> (string, [> `Git of string ]) result Lwt.t
val answer : string -> string list -> string option
