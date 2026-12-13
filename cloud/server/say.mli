(** The server's log lines on stderr, never blocking a request: a line waits in a bounded queue and a writer drains it
    when stderr takes it; past the bound, lines are dropped and counted, so a full pipe nobody reads costs log lines,
    not the server. *)

val reporter : Lwt_unix.file_descr -> bound:int -> Logs.reporter
