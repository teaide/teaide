(** Device pairing in the core: offers the owner's screen shows as a QR code, credentials for paired devices, and
    revocation that cuts a device's live sockets. The log records who paired and who was revoked; the fingerprints
    live in [.teaide/devices.json] (mode 0600), so a paired device survives a restart of the core. Devices are
    principals of their own, acting for the owner (align with docs/network.md when capabilities land). *)

type t

(** A fresh offer as the owner's screen shows it; [qr] is the link as a QR code, an SVG data URI. *)
type minted = { pairing : string; code : string; link : string; qr : string; lifetime : int }

type error = Unwritable of string  (** [.teaide/devices.json] could not be written; carries the reason. *)

val create : log:Log.t -> session:Protocol.session_id -> dir:string -> t
val offer : t -> base:string -> replaces:string option -> minted

val redeem :
  t ->
  master:string ->
  code:string ->
  name:string ->
  ( Device.t * Credential.t,
    [> `Registry of Registry.refusal | `Name of Collab.Person.Name.refusal | `Pairing of error ] )
  result

val holder : t -> string -> Registry.standing option
val revoke : t -> by:Protocol.revoker -> Protocol.device_id -> (Device.t, [> `Registry of Registry.refusal ]) result
val revoked : t -> Protocol.device_id -> unit Lwt.t
val devices : t -> Device.t list
