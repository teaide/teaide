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

  val make : pairing:string -> code:Pairing_code.t -> expires:float -> t
end

(** What a credential belongs to. *)
type standing = Paired of Device.t | Revoked of Protocol.device_id

(** Where an offer is in its single use. *)
type fate = Waiting | Redeemed | Withdrawn

(** A phone paired through the cloud: its device there and its box key, and the key its streams prove, as the cloud side writes them. *)
type bond = { peer : string; box : string; key : string }

(** Everything the registry holds, as it is kept between the cores of one machine. *)
type state = {
  offers : (Offer.t * fate) list;
  missed : float list;  (** When the wrong codes in a row were typed, newest first: only while a code was live, and only for the last {!lifetime}. *)
  minted : int;  (** Offers made so far, which names the next. *)
  issued : int;  (** Devices paired so far, which names the next. *)
  ledger : (standing * Credential.fingerprint) list;
  bonds : (Protocol.device_id * bond) list;  (** Only a bonded device's streams through the cloud open. *)
}

(** A redeemed offer: the new device and the credential only that device will ever see. *)
type paired = private { device : Device.t; credential : Credential.t; pairing : string }

val lifetime : float
val misses : int
val create : random:(int -> string) -> issued:int -> ledger:(standing * Credential.fingerprint) list -> t
val state : t -> state
val restore : random:(int -> string) -> state -> t

(** A fresh code; wrong codes typed under a live code in the last {!lifetime} still count towards {!misses}: a pairing clears them, time forgets them. *)
val offer : t -> now:float -> replaces:string option -> Offer.t

(** With [bond], the device is bound to what the bond says its credential gives it through the cloud. *)
val redeem : ?bond:(Credential.t -> bond) -> t -> now:float -> master:string -> code:string -> name:Collab.Person.Name.t -> (paired, [> `Registry of refusal ]) result
val holder : t -> string -> standing option

(** A wrong code typed where no offer could be told apart (a phone's stream that opened under no live code): it counts as {!redeem}'s do, and only while a code is live. *)
val miss : t -> now:float -> (unit, [> `Registry of refusal ]) result

(** The offers that a phone may still redeem. *)
val waiting : t -> now:float -> Offer.t list

(** Stops one offer: its code no longer pairs. *)
val withdraw : t -> string -> unit

(** A paired device that was bonded through the cloud, and its bond. *)
val bonded : t -> Protocol.device_id -> (Device.t * bond) option
val revoke : t -> Protocol.device_id -> (Device.t, [> `Registry of refusal ]) result
val devices : t -> Device.t list
val ledger : t -> (standing * Credential.fingerprint) list
