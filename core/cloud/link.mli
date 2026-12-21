(** This device's link to the cloud: presence of the account's cores, relayed streams, and the account's devices.
    It reconnects while it runs, and stops for good when the device is revoked. *)

type t

(** What the link does for this device. *)
type role =
  | Dialing  (** Opens streams to other cores ([teaide cloud connect]). *)
  | Serving of { core : Cloud_wire.Origin.t; phones : Phone.t; doors : unit -> Cloud_wire.Door.t list }
      (** Carries this core: announces it with its doors for guests, answers streams, takes direct connections, and
          bridges its paired phones' and its guests' streams. *)

type error = Offline  (** The link is not up. *)

val start : Credentials.t -> role -> say:(string -> unit) -> t

(** Closes the link and its direct listeners for good; it does not reconnect. *)
val stop : t -> unit Lwt.t

(** Says this core again, with its doors as they are now: after an invite is made or revoked. *)
val announce : t -> unit Lwt.t

(** Resolves once the cloud says this device is no longer on the account. *)
val revoked : t -> unit Lwt.t

val peers : t -> Cloud_wire.Peer.t list
val presence : t -> Cloud_wire.Peer.t list Lwt.t
val stream : t -> Cloud_wire.Device.Id.t -> (Tunnel.carrier, [> `Link of error ]) result
val known : t -> Cloud_wire.Device.Id.t -> Cloud_wire.Device.t option Lwt.t
