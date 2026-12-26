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

(** Signs a person in; [mail] is the address they came with, which makes them an admin where a company awaits it. *)
val sign_in : t -> now:float -> random:(int -> string) -> ?mail:Mail.t -> Cloud_wire.Identity.t -> name:Cloud_wire.Name.t -> (Cloud_wire.Sign_in.answer, [> `Store of error ]) result
val principal : t -> now:float -> Cloud_wire.Session.bearer -> (principal, [> `Store of error ]) result
val enrol : t -> now:float -> random:(int -> string) -> Cloud_wire.Account.t -> Cloud_wire.Enrol.t -> (Cloud_wire.Device.t, [> `Store of error ]) result
val devices : t -> Cloud_wire.Account.Id.t -> (Cloud_wire.Device.t list, [> `Store of error ]) result
val revoke : t -> now:float -> Cloud_wire.Account.Id.t -> Cloud_wire.Device.Id.t -> (Cloud_wire.Device.Id.t, [> `Store of error ]) result
val challenge : t -> now:float -> random:(int -> string) -> Cloud_wire.Device.Id.t -> (Cloud_wire.Challenge.t, [> `Store of error ]) result
val prove : t -> now:float -> random:(int -> string) -> Cloud_wire.Proof.t -> (Cloud_wire.Proof.answer, [> `Store of error ]) result

(** Where a work address at a proven domain signs in. *)
val provider_at : t -> Cloud_wire.Domain.t -> (Cloud_wire.Provider.t option, [> `Store of error ]) result

val company : t -> Cloud_wire.Account.Id.t -> (Cloud_wire.Company.standing, [> `Store of error ]) result

(** Starts setting a company up, or changes the one under way. *)
val found : t -> random:(int -> string) -> Cloud_wire.Account.Id.t -> Cloud_wire.Company.founding -> (Cloud_wire.Company.standing, [> `Store of error ]) result

(** A company under way whose domain was not looked at since [before]. *)
type due = { domain : Cloud_wire.Domain.t; record : string }

val due : t -> before:float -> Cloud_wire.Account.Id.t -> (due option, [> `Store of error ]) result

(** What a look at the domain came to: the company is there, or its record was not. *)
val looked : t -> now:float -> random:(int -> string) -> Cloud_wire.Account.Id.t -> Directory.proven option -> (Cloud_wire.Company.standing, [> `Store of error ]) result

val rule : t -> Cloud_wire.Account.Id.t -> Cloud_wire.Company.rule -> (Cloud_wire.Company.standing, [> `Store of error ]) result
val add_admin : t -> now:float -> Cloud_wire.Account.Id.t -> Cloud_wire.Email.t -> (Cloud_wire.Company.standing, [> `Store of error ]) result

(** A pass through one door of a company, for an account that signed in lately with a work account there. *)
val pass : t -> now:float -> random:(int -> string) -> Cloud_wire.Account.Id.t -> Cloud_wire.Pass.wanted -> (Cloud_wire.Pass.t, [> `Store of error ]) result

val pass_held : t -> now:float -> Cloud_wire.Pass.t -> (Cloud_wire.Pass.held, [> `Store of error ]) result

(** How long a work sign-in earns passes, and how long a pass lets in. *)
val work_lifetime : float

val pass_lifetime : float
val account_session_lifetime : float
val device_session_lifetime : float
val challenge_lifetime : float
