(** An address where a device's core accepts a direct, end-to-end encrypted connection. *)

(** Where the address is reachable from. *)
type reach = Loopback  (** This machine only. *) | Lan | Public

type t = private { reach : reach; host : Unix.inet_addr; port : int }

val make : reach -> host:Unix.inet_addr -> port:int -> t option
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
