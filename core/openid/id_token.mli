(** Verifying an OpenID Connect ID token (Core 1.0 §3.1.3.7): its signature or where it came from, the issuer, the
    audience, the expiry and the nonce. *)

(** Why the token's signature is trusted. *)
type trust =
  | Shared_secret of string  (** Signed with HS256 by the client secret; any other algorithm is refused. *)
  | Token_endpoint of { secret : string option }
      (** Taken straight from the provider's token endpoint over TLS by this client, which OpenID Connect lets stand
          in for checking the signature; an HS256 token is still checked with the client's secret, when it has one, and
          a token that says [alg: none] is refused. *)

(** Which issuer the token must name. *)
type issuer =
  | Exactly of string list  (** One of these, as written. *)
  | Per_tenant of { before : string; after : string }
      (** Microsoft's [common] endpoint: [before ^ tid ^ after], with the token's own [tid]. *)

type expected = { trust : trust; issuer : issuer; audience : string; nonce : string; now : float }

(** Whether the provider says it verified the email address. *)
type verified = Verified | Unverified | Unsaid

(** What a verified token says about the person; [others] are the claims not named here. *)
type claims = {
  issuer : string;
  subject : string;
  email : string option;
  email_verified : verified;
  name : string option;
  tenant : string option;
  object_id : string option;
  others : (string * Yojson.Safe.t) list;
}

type error =
  | Malformed
  | Unsigned  (** [alg: none]. *)
  | Wrong_algorithm of string
  | Bad_signature
  | Wrong_issuer of string
  | Wrong_audience
  | Expired
  | Wrong_nonce
  | No_subject

val verify : expected -> string -> (claims, [> `Id_token of error ]) result
