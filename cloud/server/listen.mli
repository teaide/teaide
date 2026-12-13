(** Serves a Dream handler on a TCP port. A connection whose write fails is closed and ended at once: Dream's WebSocket
    writer (httpun-ws) keeps unwritten bytes after a failed write and retries them forever, which spins the server. *)

val run : interface:string -> port:int -> Dream.handler -> unit Lwt.t
