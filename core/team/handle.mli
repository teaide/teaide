(** A person's handle in the organization, the roster's key: 1 to 39 characters of [a-z], [0-9] and [-], not starting
    or ending with [-], as GitHub logins are. *)

type t
type error = Malformed of string

val of_string : string -> (t, [> `Handle of error ]) result
val to_string : t -> string

(** The handle a display name suggests ("Maya Chen" is [maya-chen]); [person] when nothing of it is usable. *)
val of_name : string -> t

val compare : t -> t -> int
