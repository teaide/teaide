(** The integrations the core runs: their connections, the data widgets read from them, and the
    call modules widgets act through. *)

type t

val start : project:string -> path:string list -> t
val near : string -> string list
val devices : t -> Device.t list
val generation : t -> int
val read : t -> string list -> (string * Yojson.Safe.t) list
val answer : t -> name:string -> Value.t -> (Value.t, Value.t) result Lwt.t option
val consent : t -> string -> Device.consent
val changed : t -> unit Lwt.t
val connected : t -> unit Lwt.t
val call : t -> integration:string -> tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result Lwt.t
