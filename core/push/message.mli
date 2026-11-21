(** A push message body encrypted for one subscription: RFC 8291 aes128gcm, a single record. *)

type refusal = Too_long of int  (** The plaintext is longer than fits one 4096-byte record; carries its length. *)

val encrypt : ?salt:string -> ?sender:string -> Subscription.t -> string -> (string, [> `Message of refusal ]) result
