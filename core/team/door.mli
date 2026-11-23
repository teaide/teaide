(** Who comes into this core and as whom. The owner holds the launch token; everyone else comes in with an invite
    link or by signing in through the organization's identity provider, and is then a person of the roster with
    their seat and role. A person the roster lists as departed is never admitted, and their open sockets end; so do
    the sockets an invite opened once it is revoked. Invites persist (hashed) across restarts; SSO sessions live in
    memory, like the launch token. The organization's folder is [<config>/org] when the person joined one, else this
    project's [.teaide/team] (the local organization). *)

(** How a person came in. *)
type entry = Launch | By_invite of string | By_sso of string

type error =
  | Unwritable of { path : string; report : string }
  | Unknown_invite of string
  | Departed of Handle.t
  | Not_permitted of Right.t  (** The permit is for another right. *)

type t

val create : Log.t -> session:Protocol.session_id -> project:string -> org:string -> owner:Member.profile -> t
val org : t -> string
val vault : t -> Vault.t

(** The owner: the roster's entry for them, at least an approver, or their profile in a Full seat. *)
val owner : t -> Member.t

val roster : t -> Roster.t

(** The person a token admits: an invite's code or an SSO session. *)
val enter : t -> string -> (Member.t * entry) option

(** Mints a link for a person (enrolled in the roster with the role, a new one in the cheapest seat for it). *)
val invite : t -> Permit.t -> name:string -> role:Role.t -> hours:int -> (Invite.t * Invite.Code.t, [> `Door of error ]) result

val invites : t -> Invite.t list
val revoke : t -> Permit.t -> string -> (unit, [> `Door of error ]) result

(** An SSO sign-in: the person by their email (enrolled when new) with the role their groups give; answers a session
    token. *)
val sign_in : t -> Sso.claims -> Role.t -> issuer:string -> (Member.t * string, [> `Door of error ]) result

(** Deprovisions a person: departed in the roster, their invites revoked, their sessions forgotten and closed. *)
val depart : t -> by:string -> Handle.t -> (unit, [> `Door of error ]) result

(** Gives a person's GitHub login to their roster entry. *)
val github : t -> Handle.t -> login:string -> (unit, [> `Door of error ]) result

(** Resolves when what admitted the person stops admitting them. *)
val ended : t -> Handle.t -> entry -> unit Lwt.t

(** Journals who asked for a goal ([goal.asked]), so the policy knows who may not approve its work. *)
val asked : t -> Member.t -> Protocol.goal_id -> unit
