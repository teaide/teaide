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
  | Unknown_device of string  (** Not a device id of the account. *)

val create : config:string -> server:Cloud_wire.Origin.t option -> device:Cloud_wire.Name.t -> changed:(unit -> unit) -> t
val standing : t -> standing

(** Carries this core over the cloud from now on: its link is up while this computer is signed in, starts at a
    sign-in and stops at a sign-out. *)
val serve : t -> core:Cloud_wire.Origin.t -> say:(string -> unit) -> unit

(** The account's live devices as last read: after a sign-in, a revoke, and every [watch] round. *)
val devices : t -> Cloud_wire.Device.t list

val sign_in : t -> Cloud_wire.Name.t -> (Credentials.t, [> `Account of error | `Client of Client.error | `Credentials of Credentials.error ]) result Lwt.t

(** Removes this computer from the account, as far as the server answers, and forgets its sign-in. *)
val sign_out : t -> (unit, [> `Account of error | `Credentials of Credentials.error ]) result Lwt.t

val revoke : t -> string -> (unit, [> `Account of error | `Client of Client.error | `Credentials of Credentials.error ]) result Lwt.t

(** Reads the account's devices again every [every] seconds while signed in, and says so when they changed. *)
val watch : t -> every:float -> unit Lwt.t
