(** A token bucket per client for the endpoints anyone may call; the table holds at most [clients] buckets of their own,
    and the clients it has no room for share one bucket of each kind. *)

(** Whom a request comes from: an IPv4 address, an IPv6 address's /64, or a peer with no address. *)
type client

(** What a call leaves on the server; each has its own budget. *)
type kind =
  | Starting  (** It leaves something behind: a sign-in or a challenge. *)
  | Asking  (** Anything else anyone may call. *)

type limits = { starting : Limit.budget; asking : Limit.budget; clients : int  (** The most clients with buckets of their own. *) }

(** Whether a call goes on. *)
type verdict = Admitted | Refused of { retry_after : Duration.t }

type t

val empty : limits -> t
val client : peer:string -> forwarded:string option -> client
val take : t -> now:float -> client -> kind -> t * verdict
val tracked : t -> int
