(** The hosts a known_hosts file names in plain text: each name of a line's first field, [[host]:port] read as the
    host and its port. Hashed names ([|1|…]), patterns, marker lines ([@cert-authority], [@revoked]) and the keys
    themselves are skipped. *)

(** A host ssh has a key for. *)
type entry = private { host : string; port : int option }

val parsed : string -> entry list
