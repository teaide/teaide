(** A variable a remote daemon starts with: a shell name and a value of letters, digits and [. _ / : @ % + = , -], so
    the remote shell reads it as one word and never runs any of it. *)

type t
type error = Unsafe of string

val parse : name:string -> value:string -> (t, [> `Remote_variable of error ]) result

(** [NAME=VALUE]. *)
val of_assignment : string -> (t, [> `Remote_variable of error ]) result

val name : t -> string
val value : t -> string
