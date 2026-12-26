(** Invite links: each names a person, the role they come in with and when it stops admitting. The link carries a
    code, an id and a secret, minted from 40 random bytes; the book keeps only the secret's SHA-256, so a stolen book
    admits nobody, and is written with mode 0600 ([.teaide/team/invites.json]). An expired or revoked invite never
    admits; revoking a person revokes every live invite of theirs. *)

(** What a link carries: [<id>.<secret>], 16 and 64 hex digits. *)
module Code : sig
  type t
  type error = Malformed

  val of_string : string -> (t, [> `Code of error ]) result
  val to_string : t -> string
  val make : id:string -> secret:string -> (t, [> `Code of error ]) result
end

(** What an invite opens: the whole project, or one chat of it. *)
module Scope : sig
  type t = Project | Chat of Room.t
  type error = Malformed of string

  val of_string : string -> (t, [> `Scope of error ]) result
  val to_string : t -> string
  val of_protocol : Protocol.invite_scope -> (t, [> `Room of Room.error ]) result
  val to_protocol : t -> Protocol.invite_scope
end

(** Whom a link lets in: anyone who has it, or people who sign in to the cloud with a work account at the company's domain. *)
type audience = Anyone | Company of { name : Cloud_wire.Name.t; domain : Cloud_wire.Domain.t }

type state = Live | Revoked of { by : Handle.t; at : float }

type t = private {
  id : string;
  handle : Handle.t;  (** Who it admits. *)
  name : string;
  role : Role.t;
  scope : Scope.t;
  audience : audience;
  expires : float;  (** Seconds since the epoch. *)
  by : Handle.t;  (** Who minted it. *)
  state : state;
}

type refusal = Unknown_invite | Expired_invite of t | Revoked_invite of t
type error = Unreadable of string | Unwritable of { path : string; report : string }

(** Every invite minted here. *)
type book

val empty : book

val mint :
  book -> now:float -> lifetime:float -> by:Handle.t -> handle:Handle.t -> name:string -> role:Role.t -> scope:Scope.t -> audience:audience -> entropy:string -> book * t * Code.t

val revoke : book -> now:float -> by:Handle.t -> string -> (book * t, [> `Invite of refusal ]) result

val revoke_person : book -> now:float -> by:Handle.t -> Handle.t -> book * t list

val admit : book -> now:float -> Code.t -> (t, [> `Invite of refusal ]) result
val invites : book -> t list

(** A live invite by its id, and its secret's digest: the key a room link from its holder's device is sealed with. *)
val keyed : book -> now:float -> string -> (t * string, [> `Invite of refusal ]) result

(** What a link's holder seals a room link with: the invite's id, and its secret's digest. *)
val link_key : Code.t -> string * string
val to_json : book -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (book, [> `Invite of error ]) result
val read : path:string -> (book, [> `Invite of error ]) result
val write : path:string -> book -> (unit, [> `Invite of error ]) result
