(** Requests over a connection that drops and returns: unanswered ones are resent on each connection, each answer reaches its asker once. The other end remembers what
    it answered by the session and the number of a request, and numbers begin anew with each link: a link has a session of its own. Pure. *)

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
  | Dial of { attempt : int; after : Duration.t }  (** Dial again after this long. *)

type 'response event =
  | Dialed  (** The caller started dialing. *)
  | Opened  (** The connection dialed is up; said after it dropped, it is no news. *)
  | Dropped  (** The connection, or the dial, failed. *)
  | Answered of { id : int; response : 'response }
  | Abandoned of 'response  (** A failure no retry fixes, such as an unknown host key. *)

val create : session:string -> ('request, 'response) t * ('request, 'response) action list

(** The link held, while it is not closed, else a new one in a new session. *)
val standing : ('request, 'response) t option -> session:(unit -> string) -> ('request, 'response) t * ('request, 'response) action list

val session : ('request, 'response) t -> string
val ask : ('request, 'response) t -> 'request -> ('request, 'response) t * int * ('request, 'response) action list
val step : ('request, 'response) t -> 'response event -> ('request, 'response) t * ('request, 'response) action list
val state : ('request, 'response) t -> 'response state
val pending : ('request, 'response) t -> int list
