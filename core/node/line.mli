(** A link and the channel it goes over: the order of dialing a host, opening a channel to its daemon and giving the host up. A channel is a number here, given out
    anew for each dial, so what an old one says is told from what the present one does; whoever performs the actions holds its process. Pure. *)

type ('request, 'response) t

(** Where the line stands. *)
type 'response state =
  | Down of { attempt : int }  (** One dial is due; [attempt] counts the failures since the last connection. *)
  | Dialing of { attempt : int }
  | Up of { channel : int }
  | Closed of 'response  (** Given up for good: every request gets this answer. *)

type ('request, 'response) event =
  | Due  (** The time to dial has come. *)
  | Failed of { channel : int }  (** The dial for this channel did not succeed. *)
  | Ready of { channel : int }  (** The channel is open and listened to. *)
  | Finished of { channel : int }  (** The dial for this channel is over. *)
  | Lost of { channel : int }  (** The channel ended. *)
  | Answered of { channel : int; id : int; response : 'response }
  | Asked of 'request
  | Abandoned of 'response  (** A failure no retry fixes, or nobody needs the host. *)

type ('request, 'response) action =
  | Dial of { channel : int }  (** Start dialing, for a channel of this number. *)
  | Dial_after of Duration.t  (** Say [Due] after this long. *)
  | Transmit of { channel : int; id : int; request : 'request }
  | Deliver of { id : int; response : 'response }
  | Close of { channel : int }

val create : session:string -> ('request, 'response) t * ('request, 'response) action list

(** The line held, while it is not closed, else a new one in a new session. *)
val standing : ('request, 'response) t option -> session:(unit -> string) -> ('request, 'response) t * ('request, 'response) action list

val step : ('request, 'response) t -> ('request, 'response) event -> ('request, 'response) t * ('request, 'response) action list
val state : ('request, 'response) t -> 'response state
val session : ('request, 'response) t -> string

(** The number of the latest request, which its answer is delivered under. *)
val asked : ('request, 'response) t -> int
