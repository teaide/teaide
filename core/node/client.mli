(** One request to this machine's daemon over its Unix socket, and its answer. *)

val request : socket:string -> ?host:string -> Control.request -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t
val unreachable : string -> Yojson.Safe.t
