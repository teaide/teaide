(** One request to this machine's daemon over its Unix socket, and its answer. *)

val request : socket:string -> ?host:string -> Control.request -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t

(** A request the daemon answers at once ([Status], [Stop]), so one that stays silent is unreachable. *)
val prompt : socket:string -> Control.request -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t

val unreachable : string -> Yojson.Safe.t
