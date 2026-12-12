(** Who a person proves to be when they sign in. GitHub, Apple and Google join as constructors of their own. *)

type t = Dev of Name.t  (** Pseudo sign-in for local testing: the name alone, with no proof. *)

val provider : t -> string
val subject : t -> string
val of_parts : provider:string -> subject:string -> t option
