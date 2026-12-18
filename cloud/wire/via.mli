(** What a person signed in with, as TeaIDE says it: "Signed in with GitHub". *)

type t =
  | With of Provider.t
  | At_work  (** Their company's sign-in, found by their work email. *)
  | Local  (** The name alone, a sign-in for local testing a server allows only when started so. *)

val to_string : t -> string
val of_string : string -> t option

val label : t -> string
