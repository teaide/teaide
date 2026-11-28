(** Where TeaIDE lives on a remote host, relative to its home folder: letters, digits, [. _ / -] only, so it reads the
    same in the remote shell that runs the install and the daemon. *)

type t
type error = Unsafe of string

val parse : string -> (t, [> `Remote_home of error ]) result
val to_string : t -> string
