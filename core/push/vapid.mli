(** The core's VAPID key (RFC 8292): a P-256 key pair that signs every request to a push service. *)

type t

type refusal = Not_a_key  (** Not a 32-byte P-256 private scalar. *)

val generate : unit -> t
val of_octets : string -> (t, [> `Vapid of refusal ]) result
val to_octets : t -> string
val public_key : t -> string
val authorization : t -> audience:string -> subject:string -> expires:float -> string
