(** Who a person proved to be when they signed in: one account per identity. *)

(** What a provider calls a person, or a company's issuer: 1 to 1024 bytes of printable ASCII with no spaces. *)
module Subject : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
end

type t =
  | Github of { user : int }  (** GitHub's numeric user id, which a renamed login keeps. *)
  | Google of Subject.t  (** The ID token's [sub]. *)
  | Microsoft of { tenant : Subject.t; user : Subject.t }  (** The ID token's [tid] and [oid]. *)
  | Apple of Subject.t  (** The ID token's [sub]. *)
  | Work of { issuer : Subject.t; user : Subject.t }  (** A company's OpenID issuer and the person's [sub] there. *)
  | Dev of Name.t  (** The local sign-in: the name alone, with no proof. *)

val via : t -> Via.t

val provider : t -> string

val subject : t -> string
val of_parts : provider:string -> subject:string -> t option
