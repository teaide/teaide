(** This device's sign-in, kept in [cloud.json] in the person's config folder (mode 0600): the server, the account,
    its session, this device and its secret keys. *)

type t = {
  server : Cloud_wire.Origin.t;
  account : Cloud_wire.Account.t;
  session : Cloud_wire.Session.account Cloud_wire.Session.t;
  device : Cloud_wire.Device.t;
  keys : Cloud_seal.Keys.t;
  via : Cloud_wire.Via.t;  (** A [cloud.json] written before this was kept reads as the local sign-in. *)
}

(** Whether this config folder is signed in. *)
type standing = Signed_out | Signed_in of t

type error =
  | Unreadable of { path : string; report : string }
  | Unwritable of { path : string; report : string }

val path : config:string -> string
val read : config:string -> (standing, [> `Credentials of error ]) result
val write : config:string -> t -> (unit, [> `Credentials of error ]) result

(** Removes [cloud.json]: this config folder is signed out. *)
val forget : config:string -> (unit, [> `Credentials of error ]) result

val json_of_error : error -> Yojson.Safe.t
