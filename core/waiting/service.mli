(** Waiting for you: what every connected integration needs from the person, served as the [waiting] integration. *)

type t

val create : hub:Integration.Hub.t -> project:string -> t
val host : t -> (unit, [> `Hub of Integration.Hub.problem ]) result

val run : t -> arrived:(Protocol.waiting_item list -> unit Lwt.t) -> unit Lwt.t
val attached : t -> string -> (Protocol.chat_upload * string, string) result Lwt.t
