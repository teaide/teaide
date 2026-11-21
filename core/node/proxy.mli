(** A loopback port that stands in for a remote core: the browser opens [http://127.0.0.1:<port>], each connection is
    carried to the remote core (through the ssh forward), and the request's [Origin] is rewritten from this port's
    origin to the core's own, so the core's origin and token checks stay as they are. A request from any other origin
    is refused here. *)

type t = private { port : int; stop : unit -> unit Lwt.t }

(** Why a request was refused before it reached the core. *)
type refusal = Foreign_origin of string  (** The page that asked is not this port's. *)

val start : upstream:(unit -> (Lwt_unix.file_descr, string) result Lwt.t) -> remote:(unit -> string) -> t Lwt.t
val rewrite : local:string -> remote:string -> string -> (string, [> `Proxy of refusal ]) result
