(** A loopback port standing in for a remote core: it carries each connection over ssh and rewrites [Origin] from its own to the core's. *)

type t = private { port : int; stop : unit -> unit Lwt.t }

(** Why a request was refused before it reached the core. *)
type refusal = Foreign_origin of string  (** The page that asked is not this port's. *)

val start : upstream:(unit -> (Lwt_unix.file_descr, string) result Lwt.t) -> remote:(unit -> string) -> t Lwt.t
val held : ?seat:Resting.Seat.t -> unit -> Lwt_unix.file_descr Lwt.t
val joined : Lwt_unix.file_descr -> Lwt_unix.file_descr -> unit Lwt.t
val rewrite : local:string -> remote:string -> string -> (string, [> `Proxy of refusal ]) result
