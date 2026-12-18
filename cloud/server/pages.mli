(** The few pages the browser sees during a sign-in: small static HTML in Carbon's dark theme, with no script. *)

val waiting : code:Cloud_wire.User_code.t -> way:Cloud_wire.Pending.way -> continue:string -> string

val signed : string
val failed : string -> string
val expired : string
val unknown : string
