(** Fake GitHub, Google, Microsoft, Apple and a company's OpenID provider (domain [acme.test]) on loopback, and the
    cloud server's sign-in config for them, written under a scratch folder. *)

(** Who a fake provider says signed in. *)
type person = {
  user : int;  (** GitHub's numeric user id. *)
  login : string;  (** GitHub's login. *)
  name : string;
  subject : string;  (** The ID token's [sub]. *)
  email : string;
  tenant : string;  (** Microsoft's [tid]. *)
  object_id : string;  (** Microsoft's [oid]. *)
  access : string;  (** The access token handed out with the code. *)
}

(** The server's config for the fakes, and the fakes' routes. *)
type t = { config : Cloud_server.Config.t; routes : Dream.handler; key_file : string }

val make : scratch:string -> base:string -> fake:string -> secret:(string -> string) -> person:(string -> person) -> t
