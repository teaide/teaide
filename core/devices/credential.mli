(** A device's secret: 32 random bytes as 64 hex digits after the prefix [tdc_]. The device keeps it in an HttpOnly
    cookie; the core keeps only its SHA-256 fingerprint. *)

type t

(** What the core stores and compares: the SHA-256 of a credential, in hex. *)
type fingerprint

type refusal = Not_a_fingerprint  (** Not 64 lowercase hex digits. *)

val mint : random:(int -> string) -> master:string -> t
val to_string : t -> string
val fingerprint : t -> fingerprint
val presented : string -> fingerprint
val matches : fingerprint -> fingerprint -> fingerprint option
val fingerprint_to_string : fingerprint -> string
val fingerprint_of_string : string -> (fingerprint, [> `Credential of refusal ]) result
