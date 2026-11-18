(** y-protocols awareness updates: each client's clock and state, which the relay keeps and forwards. *)

(** A client's state, or its departure. *)
type presence = Present of Yojson.Safe.t | Gone

type entry = { client : int; clock : int; presence : presence }

val decode : string -> (entry list, [> `Decoder of Decoder.error ]) result
val encode : entry list -> string
val stamp : Person.t -> entry -> entry
