(** Sign-in through the organization's identity provider with OpenID Connect: the authorization code flow with PKCE
    (S256), state and nonce; the ID token signed with HS256 by the client secret (kept in the vault, never in
    [sso.json]). [<org>/sso.json] names the issuer, the client and how the provider's groups map to roles:

    {v
    {"issuer": "https://idp.example", "client_id": "teaide", "groups_claim": "groups",
     "roles": {"eng-approvers": "approver", "eng-builders": "builder", "staff": "member", "contractors": "guest"}}
    v}

    A person whose groups map to no role is refused. The highest mapped role wins. *)

type config = private { issuer : string; client_id : string; groups_claim : string; roles : (string * Role.t) list }

(** What a verified ID token says about the person. *)
type claims = { subject : string; email : string; name : string; groups : string list }

type error =
  | Unreadable_config of string
  | Undiscovered of string  (** The provider's discovery document did not read. *)
  | Unknown_state  (** A callback for no sign-in this core started, or one older than ten minutes. *)
  | Exchange_failed of string
  | Malformed_token
  | Wrong_algorithm of string
  | Bad_signature
  | Wrong_issuer of string
  | Wrong_audience
  | Expired
  | Wrong_nonce
  | No_role of string list  (** None of these groups maps to a role. *)

val read : folder:string -> (config option, [> `Sso of error ]) result

(** The highest role the groups map to. *)
val role : config -> string list -> Role.t option

(** Checks an ID token: HS256 with the secret, the issuer, the audience, the expiry and the nonce. *)
val verify : config -> secret:string -> nonce:string -> now:float -> string -> (claims, [> `Sso of error ]) result

(** Sign-ins under way, by state. *)
type t

val create : unit -> t

(** The provider's authorization address to send the browser to; [entropy] is 64 random bytes. *)
val start : t -> config -> redirect:string -> now:float -> entropy:string -> (string, [> `Sso of error ]) result Lwt.t

(** The callback: exchanges the code for the ID token and verifies it. *)
val finish : t -> config -> secret:string -> state:string -> code:string -> now:float -> (claims, [> `Sso of error ]) result Lwt.t
