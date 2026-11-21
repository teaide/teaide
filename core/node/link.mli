(** Requests and answers over a connection that drops and comes back. A request asked while the connection is down
    waits; every request not yet answered is sent again on each new connection, and the far side answers a repeated id
    from what it did the first time; each answer reaches its asker once, and an answer for an id nobody waits on is
    dropped. Pure: the caller runs the actions. *)

type ('request, 'response) t

(** Where the connection stands. *)
type 'response state =
  | Down of { attempt : int }  (** Waiting to dial; [attempt] counts the failures since the last connection. *)
  | Dialing of { attempt : int }
  | Up
  | Closed of 'response  (** Given up for good: every request gets this answer. *)

type ('request, 'response) action =
  | Transmit of { id : int; request : 'request }
  | Deliver of { id : int; response : 'response }
  | Dial of { attempt : int; after : float }  (** Dial again after this many seconds. *)

type 'response event =
  | Dialed  (** The caller started dialing. *)
  | Opened  (** The connection is up. *)
  | Dropped  (** The connection, or the dial, failed. *)
  | Answered of { id : int; response : 'response }
  | Abandoned of 'response  (** A failure no retry fixes, such as an unknown host key. *)

val create : unit -> ('request, 'response) t * ('request, 'response) action list
val ask : ('request, 'response) t -> 'request -> ('request, 'response) t * int * ('request, 'response) action list
val step : ('request, 'response) t -> 'response event -> ('request, 'response) t * ('request, 'response) action list
val state : ('request, 'response) t -> 'response state
val pending : ('request, 'response) t -> int list
