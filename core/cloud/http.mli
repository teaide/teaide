(** JSON over plain HTTP/1.1 to the cloud server: one request per connection. *)

type error =
  | Unreachable of string  (** No connection; the system's report. *)
  | Garbled of string  (** The answer was not HTTP with a JSON body. *)

(** The request's method and body. *)
type request = Get | Post of Yojson.Safe.t

val exchange : Cloud_wire.Origin.t -> path:string -> ?authorization:string -> request -> (int * Yojson.Safe.t, [> `Http of error ]) result Lwt.t
val connect : Cloud_wire.Origin.t -> (Lwt_unix.file_descr, [> `Http of error ]) result Lwt.t
val json_of_error : error -> Yojson.Safe.t
