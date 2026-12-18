(** The server's state on SQLite, through the queries sqlgg generates from [sql/]. Secrets are kept as SHA-256 digests. *)

type t

(** Why an operation did not happen. *)
type error =
  | Refused of Cloud_wire.Problem.t
  | Unavailable of string  (** The database failed; its report. *)

(** Who a bearer turned out to be. *)
type principal = Owner of Cloud_wire.Account.t | Member of Member.t

val open_ : string -> (t, [> `Store of error ]) result
val close : t -> unit
val sign_in : t -> now:float -> random:(int -> string) -> Cloud_wire.Identity.t -> name:Cloud_wire.Name.t -> (Cloud_wire.Sign_in.answer, [> `Store of error ]) result
val principal : t -> now:float -> Cloud_wire.Session.bearer -> (principal, [> `Store of error ]) result
val enrol : t -> now:float -> random:(int -> string) -> Cloud_wire.Account.t -> Cloud_wire.Enrol.t -> (Cloud_wire.Device.t, [> `Store of error ]) result
val devices : t -> Cloud_wire.Account.Id.t -> (Cloud_wire.Device.t list, [> `Store of error ]) result
val revoke : t -> now:float -> Cloud_wire.Account.Id.t -> Cloud_wire.Device.Id.t -> (Cloud_wire.Device.Id.t, [> `Store of error ]) result
val challenge : t -> now:float -> random:(int -> string) -> Cloud_wire.Device.Id.t -> (Cloud_wire.Challenge.t, [> `Store of error ]) result
val prove : t -> now:float -> random:(int -> string) -> Cloud_wire.Proof.t -> (Cloud_wire.Proof.answer, [> `Store of error ]) result
val account_session_lifetime : float
val device_session_lifetime : float
val challenge_lifetime : float
