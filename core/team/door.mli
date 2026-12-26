(** Who comes into this core and as whom. The owner holds the launch token; everyone else comes in with an invite
    link or by signing in through the organization's identity provider, and is then a person of the roster with
    their seat and role. A person the roster lists as departed is never admitted, and their open sockets end; so do
    the sockets an invite opened once it is revoked. Invites persist (hashed) across restarts; SSO sessions live in
    memory, like the launch token. The organization's folder is [<config>/org] when the person joined one, else this
    project's [.teaide/team] (the local organization). The owner is the roster's entry for them, at least an
    approver. An invite enrols its person in the roster with its role; an SSO sign-in enrols or updates the person by
    email; deprovisioning marks them departed, revokes their invites and forgets their sessions. [ended] resolves when
    what admitted a person stops admitting them, and [lapsed] names the revoked or run-out invite whose code and secret a link still carries; [asked] journals who started a goal ([goal.asked]). *)

(** How someone with a link comes: straight to this computer, or through the cloud, which asks a company link's guest for a pass. *)
type way = Straight | Through_cloud

(** How a person came in. *)
type entry = Launch | By_invite of Invite.t | By_sso of string

type error =
  | Unwritable of { path : string; report : string }
  | Unknown_invite of string
  | Departed of Handle.t
  | Not_permitted of Right.t  (** The permit is for another right. *)
  | Outside_not_allowed  (** The company keeps what its people share inside. *)
  | Above_inviter of { role : Role.t; inviter : Role.t }  (** An invite never brings in a role above its inviter's. *)

type t

(** The company whose rule keeps every link inside it, if any: live links for anyone else are revoked for good, and what they opened ends. Says whether that is news. *)
val keep : t -> Cloud_wire.Domain.t option -> [ `Turned | `Same ]

val create : Log.t -> session:Protocol.session_id -> project:string -> org:string -> owner:Member.profile -> t
val org : t -> string
val vault : t -> Vault.t

val owner : t -> Member.t

val roster : t -> Roster.t

val enter : t -> way:way -> string -> (Member.t * entry) option

val lapsed : t -> string -> Invite.t option

val invite : t -> Permit.t -> name:string -> role:Role.t -> hours:int -> scope:Invite.Scope.t -> audience:Invite.audience -> (Invite.t * Invite.Code.t, [> `Door of error ]) result

val invites : t -> Invite.t list

(** A live invite by its id, and its secret's digest, for a room link from its holder's device. *)
val keyed : t -> way:way -> string -> (Invite.t * string) option
val revoke : t -> Permit.t -> string -> (unit, [> `Door of error ]) result

val sign_in : t -> Sso.claims -> Role.t -> issuer:string -> (Member.t * string, [> `Door of error ]) result

val depart : t -> by:string -> Handle.t -> (unit, [> `Door of error ]) result

val github : t -> Handle.t -> login:string -> (unit, [> `Door of error ]) result

val ended : t -> Handle.t -> entry -> unit Lwt.t

(** The next time a person departs or an invite is revoked. *)
val changed : t -> unit Lwt.t

val asked : t -> Member.t -> Protocol.goal_id -> unit
