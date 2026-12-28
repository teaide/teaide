(** A scratch machine: a TeaIDE of its own with a home, and every process it starts written down. *)

type t = private { scratch : string; executable : string; home : string }

(** With these folders in it; the processes started from now on belong to it. *)
val made : string list -> t

(** Its processes that run now, each with what it said it is: [daemon HOME], [core FOLDER], [ssh]. *)
val living : t -> (int * string) list

val failed : t -> string -> 'a

(** An answer that must come, late as it may be. *)
val within : t -> string -> 'a Lwt.t -> 'a Lwt.t

(** Asks the machine's daemon, started first when none runs. *)
val asked : t -> string -> ?host:string -> Node.Control.request -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t

val cleaned : t -> unit
