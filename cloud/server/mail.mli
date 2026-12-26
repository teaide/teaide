(** The address a person signed in with, and who vouches that it is theirs at work. *)

type voucher =
  | Workspace  (** Google, for an account a Google Workspace owns. *)
  | Tenant of string  (** A Microsoft tenant: it says so of its own domains only. *)
  | Own_sign_in  (** The company's own OpenID sign-in, set up by this server's operator. *)
  | Nobody

type t = { email : Cloud_wire.Email.t; voucher : voucher }

(** The voucher as its word and its tenant, and back. *)
val voucher_to_parts : voucher -> string * string option

val voucher_of_parts : string * string option -> voucher option

(** A work address at the domain, vouched for by whoever may: Microsoft only through [tenant], the one holding the domain. *)
module Work : sig
  type mail := t
  type t

  val at : Cloud_wire.Domain.t -> tenant:string option -> mail -> t option
  val email : t -> Cloud_wire.Email.t
end
