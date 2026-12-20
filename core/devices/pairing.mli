(** Device pairing for this computer: offers the owner's screen shows as a QR code, credentials for paired devices,
    and revocation that cuts a device's live sockets. One registry serves every core of the machine: it lives in the
    TeaIDE home ([devices.json], mode 0600, beside its lock), so a phone paired through one project's core is known to
    every other, and whichever core holds the Wi-Fi door admits it. The file holds the credentials' SHA-256
    fingerprints and, for their five minutes, the live codes. Each core's log records who paired and who was revoked
    through it. *)

type t

(** A fresh offer as the owner's screen shows it; [qr] is the link as a QR code, an SVG data URI. *)
type minted = { pairing : string; code : string; link : string; qr : string; lifetime : int }

(** A phone that asked through the cloud and the live code this computer shows for it, under Waiting for you. *)
type asked = { pairing : string; name : string; code : string; expires : float }

type error = Unwritable of string  (** [devices.json] could not be written; carries the reason. *)

(** [dir] is the TeaIDE home; a project's own [.teaide/devices.json] from before is moved there once. *)
val create : log:Log.t -> session:Protocol.session_id -> dir:string -> project:string -> t

val offer : t -> base:string -> replaces:string option -> (minted, [> `Pairing of error ]) result

(** A phone through the cloud asks to pair: a fresh offer, which Waiting for you shows with the phone's name. It replaces
    the offer the last phone asked for, so one asked code is live at a time; [`Too_soon] within seconds of the last ask. *)
val ask : t -> base:string -> name:string -> (minted, [> `Pairing of error | `Name of Collab.Person.Name.refusal | `Too_soon ]) result

(** The phones that asked and whose codes are still live: only the owner's screen and a widget let pair phones read them. *)
val asks : t -> asked list

(** The person turned down a phone that asked: its offer stops. *)
val decline : t -> string -> (unit, [> `Pairing of error ]) result

(** A wrong code is kept like a right one: misses count across cores and restarts. *)
val redeem :
  ?bond:(Credential.t -> Registry.bond) ->
  t ->
  master:string ->
  code:string ->
  name:string ->
  ( Device.t * Credential.t,
    [> `Registry of Registry.refusal | `Name of Collab.Person.Name.refusal | `Pairing of error ] )
  result

val holder : t -> string -> Registry.standing option

(** The live offers, whose codes a phone through the cloud may prove. *)
val waiting : t -> Registry.Offer.t list

(** A phone through the cloud proved none of the live codes. *)
val missed : t -> (unit, [> `Registry of Registry.refusal | `Pairing of error ]) result

(** A device paired through the cloud and its bond, which its streams through the cloud must match. *)
val bonded : t -> Protocol.device_id -> (Device.t * Registry.bond) option
val revoke : t -> by:Protocol.revoker -> Protocol.device_id -> (Device.t, [> `Registry of Registry.refusal | `Pairing of error ]) result
val revoked : t -> Protocol.device_id -> unit Lwt.t
val devices : t -> Device.t list

(** Cuts, every second, the sockets of devices another core revoked. *)
val watch : t -> unit Lwt.t
