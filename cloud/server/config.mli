(** Where the server's sign-in clients come from: a JSON file the operator writes ([--config] or
    [TEAIDE_CLOUD_CONFIG]), never the repository. docs/cloud.md, "Configuring sign-in", shows it. Every URL is HTTPS,
    or plain HTTP to this machine's loopback for a fake provider in tests. *)

(** A client registered with a provider: its id and its secret. *)
type client = { id : string; secret : string }

(** Where a person is sent, and where the code is traded for tokens. *)
type endpoints = { authorize : string; token : string }

type github = { client : client; endpoints : endpoints; api : string  (** GitHub's REST API, for [GET /user]. *) }
type oidc = { client : client; endpoints : endpoints; issuer : Openid.Id_token.issuer }

(** Sign in with Apple: its client secret is a JWT this server signs with the key Apple gave out. *)
type apple = { id : string; team : string; key_id : string; key : Mirage_crypto_ec.P256.Dsa.priv; endpoints : endpoints; issuer : string }

(** A company's sign-in for the work email addresses of one domain: its OpenID issuer, found by discovery. *)
type company = { domain : string; issuer : string; client : client }

type provider = Github of github | Google of oidc | Microsoft of oidc | Apple of apple

type t = private {
  base : string;  (** This server's public origin, which the callback URLs start with. *)
  providers : provider list;
  companies : company list;
  local : Cloud_wire.Pending.local;
}

val bare : base:string -> local:Cloud_wire.Pending.local -> t

val read : path:string -> base:string -> local:Cloud_wire.Pending.local -> (t, [> `Config of string ]) result
val provider : t -> Cloud_wire.Provider.t -> provider option
val company : t -> Cloud_wire.Email.t -> company option
val offer : t -> Cloud_wire.Pending.offer

val callback : t -> Cloud_wire.Pending.way -> string
