(** A byte connection to an origin: TCP for [http://]; for [https://], TLS through the system's libcurl, checked against
    the system's roots and the host name. [TEAIDE_CLOUD_CA] names the only root for an [https://] loopback origin.
    Requests over it carry [traceparent] when this process records the span they are made under. *)

type t

type error =
  | Unreachable of string  (** No connection; the system's report. *)
  | Untrusted of string  (** The server's certificate failed the check of its roots or its host name. *)

val open_ : Cloud_wire.Origin.t -> (t, [> `Line of error ]) result Lwt.t
val tcp : host:string -> port:int -> (Lwt_unix.file_descr, [> `Line of error ]) result Lwt.t
val traceparent : unit -> string list
val input : t -> Lwt_io.input_channel
val output : t -> Lwt_io.output_channel
val close : t -> unit Lwt.t
val describe : error -> string
