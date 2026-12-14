(** Where a dev server says it serves, read from one line of its output. *)

(** The first local address the line announces: [http(s)://] with localhost, 127.0.0.1, 0.0.0.0, [[::]] or [[::1]] and
    a port, the wildcards shown as localhost; a bare [host:port] only after [Local:], so [db at localhost:5432] is not
    one. *)
val address : string -> string option
