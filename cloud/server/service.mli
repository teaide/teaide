(** The server's HTTP face: sign-in, devices, challenge-response sessions, and [/link] (rendezvous and relay). *)

(** What the server lets through: an account's relay, each client's calls to the endpoints anyone may call, and the sign-ins under way. *)
type limits = { relay : Limit.budget; callers : Gate.limits; pending : int  (** The most sign-ins under way at once. *) }

(** The hosted server's limits (docs/cloud.md, "Limits"). *)
val launch : limits

val handler : Store.t -> Config.t -> limits -> idle:float -> Dream.handler
