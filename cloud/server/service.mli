(** The server's HTTP face: sign-in, devices, challenge-response sessions, and [/link] (rendezvous and relay). *)

val handler : Store.t -> Config.t -> Limit.budget -> idle:float -> Dream.handler
