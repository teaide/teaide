(** Stream sockets that no program started later holds: a socket a child inherits stays open after its owner closed it or ended,
    and whoever is at the other end waits for an answer nobody will give. *)

val opened : Unix.socket_domain -> Lwt_unix.file_descr
val accepted : Lwt_unix.file_descr -> (Lwt_unix.file_descr * Unix.sockaddr) Lwt.t
val pair : unit -> Lwt_unix.file_descr * Lwt_unix.file_descr
