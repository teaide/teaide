(** Invite links: each names a person, the role they come in with and when it stops admitting. The link carries a
    code, an id and a secret; the book keeps only the secret's SHA-256, so a stolen book admits nobody, and is written
    with mode 0600 ([.teaide/team/invites.json]). An expired or revoked invite never admits. *)

(** What a link carries: [<id>.<secret>], 16 and 64 hex digits. *)
module Code : sig
  type t
  type error = Malformed

  val of_string : string -> (t, [> `Code of error ]) result
  val to_string : t -> string
  val make : id:string -> secret:string -> (t, [> `Code of error ]) result
end

type state = Live | Revoked of { by : Handle.t; at : float }

type t = private {
  id : string;
  handle : Handle.t;  (** Who it admits. *)
  name : string;
  role : Role.t;
  expires : float;  (** Seconds since the epoch. *)
  by : Handle.t;  (** Who minted it. *)
  state : state;
}

type refusal = Unknown_invite | Expired_invite of t | Revoked_invite of t
type error = Unreadable of string | Unwritable of { path : string; report : string }

(** Every invite minted here. *)
type book

val empty : book

(** [entropy] is 40 random bytes: the id's 8 and the secret's 32. *)
val mint : book -> now:float -> lifetime:float -> by:Handle.t -> handle:Handle.t -> name:string -> role:Role.t -> entropy:string -> book * t * Code.t

val revoke : book -> now:float -> by:Handle.t -> string -> (book * t, [> `Invite of refusal ]) result

(** Revokes every live invite of a person. *)
val revoke_person : book -> now:float -> by:Handle.t -> Handle.t -> book * t list

val admit : book -> now:float -> Code.t -> (t, [> `Invite of refusal ]) result
val invites : book -> t list
val to_json : book -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (book, [> `Invite of error ]) result
val read : path:string -> (book, [> `Invite of error ]) result
val write : path:string -> book -> (unit, [> `Invite of error ]) result
