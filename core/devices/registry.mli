(** Who may pair and who has: live pairing offers, paired devices and the fingerprints of their credentials, and
    devices that were revoked. In memory and free of effects; {!Pairing} persists it and logs what happens. *)

type t

type refusal =
  | Code_unknown  (** No offer has this code. *)
  | Code_used  (** The offer was redeemed already: a code pairs one device. *)
  | Code_expired  (** The offer outlived {!lifetime}, or a newer code replaced it. *)
  | Locked  (** Too many wrong codes in a row: every live offer was withdrawn. *)
  | Device_unknown of Protocol.device_id  (** No paired device has this id. *)

(** A code the owner's screen shows, valid once until [expires]. *)
module Offer : sig
  type t = private { pairing : string; code : Pairing_code.t; expires : float }
end

(** What a credential belongs to. *)
type standing = Paired of Device.t | Revoked of Protocol.device_id

(** A redeemed offer: the new device and the credential only that device will ever see. *)
type paired = private { device : Device.t; credential : Credential.t; pairing : string }

val lifetime : float
val misses : int
val create : random:(int -> string) -> issued:int -> ledger:(standing * Credential.fingerprint) list -> t
val offer : t -> now:float -> replaces:string option -> Offer.t
val redeem : t -> now:float -> master:string -> code:string -> name:Collab.Person.Name.t -> (paired, [> `Registry of refusal ]) result
val holder : t -> string -> standing option
val revoke : t -> Protocol.device_id -> (Device.t, [> `Registry of refusal ]) result
val devices : t -> Device.t list
val ledger : t -> (standing * Credential.fingerprint) list
