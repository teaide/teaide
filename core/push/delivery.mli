(** Sends one encrypted message to a subscription's push service (RFC 8030 with VAPID). *)

type urgency = Very_low | Low | Normal | High

type failure =
  | Gone  (** 404 or 410: the subscription expired or was removed; the caller drops it. *)
  | Refused of { status : Status.t; reason : string }  (** Any other non-2xx answer, with the body. *)
  | Unreachable of string  (** The push service could not be reached; carries libcurl's reason. *)

val send :
  Vapid.t ->
  subject:string ->
  urgency:urgency ->
  ttl:int ->
  Subscription.t ->
  string ->
  (unit, [> `Delivery of failure | `Message of Message.refusal ]) result Lwt.t
