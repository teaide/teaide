(** This computer's place in the person's TeaIDE account (docs/cloud.md): the server it signs in to, from
    [TEAIDE_CLOUD] or an earlier sign-in, whether it is signed in, and the account's devices as last read. *)

type t

(** Where this computer stands with the cloud. *)
type standing =
  | Unconfigured  (** No server: [TEAIDE_CLOUD] is unset and this computer never signed in. *)
  | Signed_out of Cloud_wire.Origin.t
  | Signed_in of Credentials.t

type error =
  | No_server
  | Not_signed_in
  | Not_signing_in  (** No sign-in waits for the browser. *)
  | Unknown_device of string  (** Not a device id of the account. *)

(** How the last sign-in in the browser ended, when it did not sign in. *)
type ended = Expired | Failed of string

(** A sign-in that finishes in the browser, as this computer follows it. *)
type attempt =
  | Idle
  | Pending of { way : Cloud_wire.Pending.way; started : Cloud_wire.Pending.started; until : float }
  | Ended of ended

val create :
  config:string ->
  server:Cloud_wire.Origin.t option ->
  device:Cloud_wire.Name.t ->
  browse:(string -> unit Lwt.t) ->
  every:float ->
  changed:(unit -> unit) ->
  t
val standing : t -> standing

val serve : t -> core:Cloud_wire.Origin.t -> phones:Phone.t -> doors:(unit -> Cloud_wire.Door.t list) -> say:(string -> unit) -> unit

(** Says this core's doors to the cloud again, once its invites changed. *)
val announce : t -> unit Lwt.t

(** This device, while it is signed in and serves its core over a link: the Mac a guest's invite through the cloud names. *)
val here : t -> Cloud_wire.Device.t option

val devices : t -> Cloud_wire.Device.t list

(** How the account stands with companies, as last read; none before that, signed out, or on a cloud without companies. *)
val company : t -> Cloud_wire.Company.standing option

val run_company : t -> Client.act -> (unit, [> `Account of error | `Client of Client.error ]) result Lwt.t

(** Whom the cloud gave this pass to. *)
val passed : t -> Cloud_wire.Pass.t -> (Cloud_wire.Pass.held, [> `Account of error | `Client of Client.error ]) result Lwt.t

val sign_in : t -> Cloud_wire.Name.t -> (Client.login, [> `Account of error | `Client of Client.error | `Credentials of Credentials.error ]) result Lwt.t
val offer : t -> Cloud_wire.Pending.offer option
val attempt : t -> attempt
val begin_ : t -> Cloud_wire.Pending.way -> (Cloud_wire.Pending.started, [> `Account of error | `Client of Client.error ]) result Lwt.t
val stop : t -> (unit, [> `Account of error ]) result
val reopen : t -> (unit, [> `Account of error ]) result Lwt.t

val sign_out : t -> (unit, [> `Account of error | `Credentials of Credentials.error ]) result Lwt.t

val revoke : t -> string -> (unit, [> `Account of error | `Client of Client.error | `Credentials of Credentials.error ]) result Lwt.t


val watch : t -> every:float -> unit Lwt.t
