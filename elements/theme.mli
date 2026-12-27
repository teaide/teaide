(** The Carbon theme the page shows, as [Look] put it on the root element. *)

type t = Dark | Light

val carbon : t -> string
val shown : unit -> t
val tell : unit -> unit

type following

val follow : (unit -> unit) -> following
val leave : following -> unit
