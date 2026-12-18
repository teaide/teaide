(** Push notifications for paired devices: each device's subscription, and a loop that follows the log and sends every
    new notice a device wants (an agent asks, a consent waits, a diff is ready, a merge conflicts, an agent fails, a
    goal ends, a question is answered) to it, encrypted for that browser alone. Subscriptions live in
    [.teaide/push/subscriptions.json] (mode 0600); the VAPID key in the Keychain or a 0600 file, never the repository. *)

type t

type failure =
  | Unsubscribed  (** The device has no push subscription. *)
  | Undelivered of string  (** The push service did not take the message; carries why. *)

val create : log:Log.t -> session:Protocol.session_id -> dir:string -> keys:Push.Keys.t -> subject:string -> also:string option -> t
val key : t -> (string * Push.Keys.kept, [ `Keys of Push.Keys.error | `Keychain of Integration.Keychain.error ]) result Lwt.t
val subscribe : t -> device:Protocol.device_id -> Yojson.Safe.t -> (unit, [> `Subscription of Push.Subscription.refusal ]) result
val unsubscribe : t -> device:Protocol.device_id -> endpoint:string -> unit
val test : t -> device:Protocol.device_id -> (unit, [> `Outbox of failure ]) result Lwt.t
val announce : t -> title:string -> body:string -> tag:string -> unit Lwt.t
val run : t -> unit Lwt.t
